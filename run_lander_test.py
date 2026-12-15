"""Run the TEST build of lander.asm in py65 and compare it with ref/lander.py.

    python run_lander_test.py                    all checks, 256 frames, 12 x 10 tiles
    python run_lander_test.py --frames=32        fewer frames
    python run_lander_test.py --grid=14x10       other grid size
    python run_lander_test.py --view=d           view from ref/lander.py VIEWS (CY, CAMH, rows)
    python run_lander_test.py --fog=4            rows that fade in at the back (default 2)
    python run_lander_test.py --cut=4            character rows cut at the bottom (default 0)
    python run_lander_test.py --profile          cycles by routine (V1 and V2)
    python run_lander_test.py --budget           cycles only, for several grid sizes
"""
import os
import shutil
import subprocess
import sys

import run_test as T  # sets up the py65 and ref paths
import lander as L
import gen_lander

R = T.R
ROOT = T.ROOT
SCREENS = (0x4000, 0xC000)
FRAMECNT = 0x03          # zero page, lib/zp.asm
ASM = T.ASM if os.path.exists(T.ASM) else shutil.which("64tass")


def build(name, tilesx=12, tilesz=10, **defines):
    gen_lander.main(tilesx, tilesz)
    os.makedirs(T.BUILD, exist_ok=True)
    prg = os.path.join(T.BUILD, name + ".prg")
    lbl = os.path.join(T.BUILD, name + ".lbl")
    cmd = [ASM, "-a", "-q", "lander.asm", "-o", prg, "-l", lbl, "-D", "TEST=1",
           "-D", "TILESX=%d" % tilesx, "-D", "TILESZ=%d" % tilesz]
    for k, v in defines.items():
        cmd += ["-D", "%s=%d" % (k, v)]
    subprocess.run(cmd, cwd=ROOT, check=True)
    return load(name)


def load(name):
    """A machine from build/<name>.prg and .lbl, run up to main_loop (no compiling, so it is safe
    in several processes at once)."""
    prg = os.path.join(T.BUILD, name + ".prg")
    lbl = os.path.join(T.BUILD, name + ".lbl")
    labels = {}
    with open(lbl) as f:
        for line in f:
            parts = line.split("=")
            if len(parts) == 2:
                v = parts[1].strip()
                try:
                    labels[parts[0].strip()] = int(v[1:], 16) if v.startswith("$") else int(v)
                except ValueError:
                    pass
    machine = T.Machine(prg, labels)
    machine.run_to(labels["main_loop"])     # set up: screen RAM as the program leaves it
    machine.screens = {a: list(machine.mem[a:a + 1000]) for a in SCREENS}
    return machine


def corners(machine):
    mem, lb = machine.mem, machine.labels
    n = (L.TILESX + 1) * (L.TILESZ + 1)
    out = []
    for axis in ("scrx", "scry"):
        lo, hi = lb[axis + "lo"], lb[axis + "hi"]
        vals = [mem[lo + i] | mem[hi + i] << 8 for i in range(n)]
        out.append([v - 65536 if v >= 32768 else v for v in vals])
    return out


def frame(machine, t, cells, check=True):
    """Render frame t; check corners, bitmap and screen RAM. Returns (cycles, image, cls)."""
    lb, mem = machine.labels, machine.mem
    if machine.mpu.pc != lb["main_loop"]:
        machine.run_to(lb["main_loop"])
    assert mem[FRAMECNT] == t & 255
    cycles = machine.run_to(lb["frame_done"])
    if not check:
        return cycles, None, None
    sx, sy = L.corners(*L.path(t))
    got = corners(machine)
    if got != [sx, sy]:
        raise AssertionError("frame %d: corners differ\n got  %s\n want %s" % (t, got, [sx, sy]))
    img, cls, _ = L.render(t)
    want = bytes(R.to_bitmap(img))
    base = mem[T.BACKHI] << 8
    if bytes(mem[base:base + 8000]) != want:
        raise AssertionError(T.diff_report("frame %d" % t, bytes(mem[base:base + 8000]), want))
    if cells:
        back = SCREENS[1 if mem[T.BACKHI] == 0xE0 else 0]
        machine.screens[back] = L.cells(cls)
    for a in SCREENS:
        got_s = list(mem[a:a + 1000])
        if got_s != machine.screens[a]:
            bad = [i for i in range(1000) if got_s[i] != machine.screens[a][i]]
            raise AssertionError("frame %d: screen RAM $%04x differs in %d cells, first %d (got $%02x, want $%02x)"
                                 % (t, a, len(bad), bad[0], got_s[bad[0]], machine.screens[a][bad[0]]))
    return cycles, img, cls


def report(cycles):
    avg, worst = sum(cycles) // len(cycles), max(cycles)
    print("    cycles/frame min %d avg %d max %d (py65, 1 MHz, no VIC cycle stealing)" % (min(cycles), avg, worst))
    for name, budget in (("PAL", T.PAL_FRAME), ("NTSC", T.NTSC_FRAME)):
        need = worst / budget
        print("    %-4s worst frame needs %.1fx; load at 48x %.0f %%, at 64x %.0f %%; stock 1 MHz: %.1f fps"
              % (name, need, 100 * worst / (48 * budget), 100 * worst / (64 * budget),
                 (50 if name == "PAL" else 60) / max(1, -(-worst // budget))))
    return avg, worst


def animation(frames, cells, clear, grid=(12, 10)):
    name = "V%d CLEAR=%d %dx%d" % (2 if cells else 1, clear, grid[0], grid[1])
    print("%s, %d frames" % (name, frames))
    machine = build("lander_test", grid[0], grid[1], CELLS=cells, CLEAR=clear)
    cycles, images, wrong, worst_wrong = [], set(), [0, 0], 0.0
    for t in range(frames):
        c, img, cls = frame(machine, t, cells)
        cycles.append(c)
        images.add(bytes(R.to_bitmap(img)))
        if cells:
            bad, total = L.wrong_pixels(img, cls, L.cells(cls))
            wrong[0] += bad
            wrong[1] += total
            worst_wrong = max(worst_wrong, bad / max(1, total))
    assert len(images) > frames // 2, "frames hardly change: the test is vacuous"
    print("    corners, pixels%s exact; %d distinct images" % (" and screen RAM" if cells else "", len(images)))
    if cells:
        print("    wrong colour: %.2f %% of the %%01/%%10 pixels on average, worst frame %.2f %%"
              % (100 * wrong[0] / max(1, wrong[1]), 100 * worst_wrong))
    return report(cycles)


def selftest():
    print("self test: corrupt tile levels, clearing and cell colours, expect mismatches")

    def must_fail(machine, cells, frames, what):
        try:
            for t in range(frames):
                frame(machine, t, cells)
        except AssertionError as e:
            print("    %s detected: %s" % (what, str(e).splitlines()[0]))
            return
        raise AssertionError("%s still passes: the test is vacuous" % what)

    m = build("lander_broken")
    for a in range(m.labels["tilemap"], m.labels["tilemap"] + 4096):
        if m.mem[a] & 15 == 6:
            m.mem[a] ^= 1
    must_fail(m, 0, 16, "tile level")
    m = build("lander_broken", CELLS=1)
    m.mem[m.labels["cellbyte"] + 1] ^= 0x11
    must_fail(m, 1, 256, "sea colour")
    m = build("lander_broken")
    step = m.labels["cstores"] + 8 * 3 + 2      # operand of sbc #8: skip every other cell
    assert m.mem[step] == 8
    m.mem[step] = 16
    must_fail(m, 0, 16, "clearing")
    m = build("lander_broken")
    m.mem[m.labels["recipz0"] + 200] ^= 4
    must_fail(m, 0, 64, "1/z table")


GROUPS = [
    ("start", "setup and main loop"), ("clear_back", "clear"), ("wait_flip", "setup and main loop"),
    ("smul", "projection"), ("draw_land", "projection"), ("tiles", "tile loop"),
    ("set_dbase", "clear"), ("paint", "colours (screen RAM)"), ("clear_dirty", "clear"),
    ("clear_cells", "colours (screen RAM)"),
    ("draw_polyn", "triangle setup"), ("qtab_init", "data"), ("clamp_row", "triangle setup"),
    ("set_side", "edge setup and division"), ("fwalk", "edge walk"), ("above", "edge setup and division"),
    ("walk", "edge walk"),
    ("fill", "fill: row setup"), ("fedge", "fill: masked edge bytes"), ("ffull", "fill: full byte setup"),
    ("chain", "fill: full byte stores"), ("chain_lo", "data"),
]


def profile(cells, clear, frames=64, grid=(12, 10)):
    machine = build("lander_prof", grid[0], grid[1], CELLS=cells, CLEAR=clear)
    machine.run_to(machine.labels["main_loop"])
    machine.cycles_by_pc = {}
    total = 0
    for _ in range(frames):
        total += machine.run_to(machine.labels["frame_done"])
        machine.run_to(machine.labels["main_loop"])
    starts = sorted((machine.labels[n], g) for n, g in GROUPS if n in machine.labels)
    sums = {}
    for pc, c in machine.cycles_by_pc.items():
        group = "data"
        for addr, g in starts:
            if pc >= addr:
                group = g
        sums[group] = sums.get(group, 0) + c
    whole = sum(sums.values())
    print("profile V%d CLEAR=%d, %d frames, avg %d cycles/frame (py65)" % (2 if cells else 1, clear, frames,
                                                                            whole // frames))
    for group, c in sorted(sums.items(), key=lambda kv: -kv[1]):
        print("    %-28s %7d cycles/frame %5.1f %%" % (group, c // frames, 100 * c / whole))


def budget(frames):
    print("budget: worst frame over %d frames, V1, CLEAR=1 (cycles only)" % frames)
    for grid in ((12, 10), (12, 9), (12, 8), (10, 10), (10, 8), (8, 8)):
        try:
            gen_lander.setup(*grid)
            L.check_bounds()
        except AssertionError:
            print("    %dx%d: does not fit the 8 bit limits" % grid)
            continue
        machine = build("lander_budget", grid[0], grid[1])
        cyc = [frame(machine, t, 0, check=False)[0] for t in range(frames)]
        worst = max(cyc)
        print("    %2dx%-2d avg %6d max %6d  PAL needs %.1fx, NTSC %.1fx" % (
            grid[0], grid[1], sum(cyc) // frames, worst, worst / T.PAL_FRAME, worst / T.NTSC_FRAME))
    gen_lander.setup(12, 10)


def main():
    args = sys.argv[1:]
    frames = next((int(a.split("=")[1]) for a in args if a.startswith("--frames=")), 256)
    grid = next((tuple(int(v) for v in a.split("=")[1].split("x")) for a in args if a.startswith("--grid=")),
                None)
    view = next((a.split("=")[1] for a in args if a.startswith("--view=")), None)
    if view:
        cy, camh, rows = L.VIEWS[view]
        gen_lander.setup(cy=cy, camh=camh)      # stays set for every build below
        grid = grid or (12, rows)
        print("view %s: CY %d, CAMH %d" % (view, cy, camh))
    grid = grid or (12, 10)
    fog = next((int(a.split("=")[1]) for a in args if a.startswith("--fog=")), None)
    if fog is not None:
        gen_lander.setup(fogrows=fog)
    cut = next((int(a.split("=")[1]) for a in args if a.startswith("--cut=")), None)
    if cut is not None:
        gen_lander.setup(cutrows=cut)
    print("fog rows: %d, cut rows: %d" % (L.FOGROWS, L.CUTROWS))
    if "--profile" in args:
        profile(0, 1, grid=grid)
        profile(1, 1, grid=grid)
        return
    if "--budget" in args:
        budget(frames)
        return
    L.check_bounds()
    animation(frames, 0, 1, grid)
    animation(frames, 1, 1, grid)
    animation(frames, 0, 0, grid)
    animation(frames, 1, 0, grid)
    selftest()
    print("OK")


if __name__ == "__main__":
    main()
