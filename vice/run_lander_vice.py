"""Check lander.prg in VICE (x64sc): start the program from the monitor with stub
ROMs (no real ROMs needed), freeze after frame n, screenshot, compare every pixel
and colour with ref/lander.py.

    python vice/run_lander_vice.py [--cells] [--ntsc] [--view=d] [--fog=n] [--cut=n] [--joy] [frame ...]
                                                        default frames: 112 113
--joy checks the JOY=1 build: the monitor holds "up + right" from the first frame on
(default frames: 40 41).
--craft (with --view=d --cut=5) adds the craft: CRAFT=1 build, the same joystick, and
the sprites are compared too (default frames: 2 40 41).
--fly (with --view=d --cut=5) flies it: FLY=1 build, "fire + up" held from the pad on
(default frames: 1 40 90); the panel is compared too.

Needs x64sc: on Linux with xvfb-run on the PATH; elsewhere x64sc from the environment
variable X64SC, the PATH or the VICE folder of the development machine (started once per
frame, minimized). Screenshots are written next to this script.
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
import run_lander_test as LT  # noqa: E402  (sets up the paths)
import lander as L  # noqa: E402
from run_vice import read_png  # noqa: E402

STUB = os.path.join(ROOT, "build", "stubrom")
WIN_VICE = r"e:\Retro Gaming\_commodore64_\_emulators_\GTK3VICE-3.10-win64\bin\x64sc.exe"


def vice_command():
    """x64sc, behind xvfb-run where that exists (headless Linux)."""
    exe = os.environ.get("X64SC") or shutil.which("x64sc") or (WIN_VICE if os.path.exists(WIN_VICE) else None)
    assert exe, "x64sc not found: set X64SC"
    if shutil.which("xvfb-run"):
        return ["xvfb-run", "-a", "-s", "-screen 0 800x600x24", exe]
    return [exe, "-minimized"]     # no window flashing on the desktop


def stub_roms():
    os.makedirs(STUB, exist_ok=True)
    kernal = bytearray(8192)
    kernal[0:3] = b"\x4c\x00\xe0"                   # $e000: jmp $e000
    for vec in (0x1FFA, 0x1FFC, 0x1FFE):             # NMI, reset, IRQ -> $e000
        kernal[vec:vec + 2] = b"\x00\xe0"
    for name, data in (("kernal.rom", kernal), ("basic.rom", bytes(8192)), ("chargen.rom", bytes(4096))):
        with open(os.path.join(STUB, name), "wb") as f:
            f.write(data)


def build(name, n, cells, joy=False, craft=False, fly=False, mux=False):
    LT.gen_lander.main(L.TILESX, L.TILESZ)
    if craft:
        import gen_craft
        gen_craft.main()
    prg = os.path.join(LT.T.BUILD, name + ".prg")
    # even start: buffer A shows even frames from it; the joystick camera moves from 0 on
    start = 0 if joy else max(0, (n - 2) & ~1)
    lbl = prg[:-4] + ".lbl"
    subprocess.run([LT.ASM, "-a", "-q", "lander.asm", "-o", prg, "-l", lbl, "-D", "SHOWFPS=0",
                    "-D", "TILESX=%d" % L.TILESX, "-D", "TILESZ=%d" % L.TILESZ,
                    "-D", "JOY=%d" % joy, "-D", "CRAFT=%d" % craft, "-D", "FLY=%d" % fly, "-D", "BOOT=0", "-D", "MUXTEST=%d" % mux, "-D", "CELLS=%d" % cells, "-D", "STARTFRAME=%d" % start, "-D", "STOPAT=%d" % n],
                   cwd=ROOT, check=True)
    labels = {}
    for line in open(lbl):
        name, _, value = line.partition("=")
        value = value.strip()
        if value.startswith("$"):
            labels[name.strip()] = int(value[1:], 16)
    return prg, n - start, labels


def compare(shot, want):
    """Find the 320x200 display window; every colour number must map to one RGB and back."""
    rows = read_png(shot)
    height, width = len(rows), len(rows[0])
    best = None
    for oy in range(height - 199):
        for ox in range(width - 319):
            seen, back, bad = {}, {}, 0
            for y in range(200):
                got = rows[oy + y]
                for x in range(320):
                    c, rgb = want[y][x], got[ox + x]
                    if seen.setdefault(c, rgb) != rgb or back.setdefault(rgb, c) != c:
                        bad += 1
                if best is not None and bad >= best[0]:
                    break
            else:
                best = (bad, ox, oy, seen)
            if best[0] == 0:
                return best
    return best


def main():
    args = sys.argv[1:]
    cells = 1 if "--cells" in args else 0
    model = "-ntsc" if "--ntsc" in args else "-pal"
    fly = "--fly" in args
    mux = "--mux" in args
    shots = "--shots" in args
    craft = fly or "--craft" in args
    joy = craft or "--joy" in args
    held = L.JOY_UP | (L.JOY_FIRE if fly else L.JOY_RIGHT)
    if shots:
        held |= 32
    frames = [int(a) for a in args if a.isdigit()] or ([1, 40, 90] if fly else [2, 40, 41] if craft else [40, 41] if joy else [112, 113])
    opt = {a.split("=")[0]: a.split("=")[1] for a in args if a.startswith("--") and "=" in a}
    if "--view" in opt:
        cy, camh, rows = L.VIEWS[opt["--view"]]
        LT.gen_lander.setup(12, rows, cy, camh)
    if "--fog" in opt:
        LT.gen_lander.setup(fogrows=int(opt["--fog"]))
    if "--cut" in opt:
        LT.gen_lander.setup(cutrows=int(opt["--cut"]))
    stub_roms()
    failed = False
    for n in frames:
        tag = "lander_v%d_frame%d%s" % (2 if cells else 1, n, "_ntsc" if model == "-ntsc" else "")
        tag += "_mux" if mux else ""
        tag += "_shots" if shots else ""
        tag += "_fly" if fly else "_craft" if craft else "_joy" if joy else ""
        prg, shown, labels = build(tag, n, cells, joy, craft, fly, mux)
        halt, press = labels["halt"], ""
        if joy:     # stop before the first frame and hold the joystick through joyinj
            press = "break %04x\ng 080d\n> %04x %02x\ndel 2\n" % (
                labels["main_loop"], labels["joyinj"], 0xFF ^ held)
        mon = os.path.join(LT.T.BUILD, tag + ".mon")
        shot = os.path.join(HERE, tag + ".png")
        if os.path.exists(shot):
            os.remove(shot)
        with open(mon, "w") as f:
            # stop in the halt loop, let about three more video frames pass (3 cycles per
            # pass), so that the screenshot shows the buffer flipped in, then take it
            f.write('load "%s" 0 0801\nbreak %04x\n%signore 1 20000\ng\nscreenshot "%s" 2\n%squit\n'
                    % (prg.replace(os.sep, "/"), halt, press or "g 080d\n", shot.replace(os.sep, "/"),
                       'save "%s.mem" 0 0000 cfff\n' % mon.replace(os.sep, "/")[:-4] if "--dump" in args else ""))
        run = subprocess.run(vice_command() + [model,
                        "-kernal", os.path.join(STUB, "kernal.rom"), "-basic", os.path.join(STUB, "basic.rom"),
                        "-chargen", os.path.join(STUB, "chargen.rom"), "-drive8type", "0", "+sound", "-warp",
                        "-VICIIfilter", "0", "-moncommands", mon,
                        "-limitcycles", str(4000000 + 1400000 * (shown + 2))],
                       capture_output=True, text=True, timeout=300)
        assert os.path.exists(shot), "VICE wrote no screenshot: " + (run.stdout + run.stderr)[-1200:]
        if fly:
            import lander_fly as F
            import lander_ship as SH
            cam = F.fly_start()
            for _ in range(shown + 1):
                cam = F.fly_step(cam, held)
            img, cls, camh, below = F.render(cam)
            print("    frame %d: alt %d, %d below the camera, mode %d" % (n, cam["alt"] >> 8, below, cam["mode"]))
        elif craft:
            import lander_ship as SH
            cam = SH.craft_start()
            for _ in range(shown + 1):
                cam = SH.craft_step(cam, held)
            img, cls, _ = SH.render_land(cam)
        elif joy:
            cam = L.camera_start()
            for _ in range(shown + 1):
                cam = L.camera_step(cam, held)
            img, cls, _ = L.render_at(cam["x"], cam["z"], cam["h"])
        else:
            img, cls, _ = L.render(n)
        screen = L.cells(cls) if cells else [0 if i >= 1000 - 40 * L.CUTROWS else L.CELL[L.LAND] for i in range(1000)]
        if craft:
            plume = pool = None
            if fly and (mux or shots):
                import lander_mux as MX
                import lander_shots as SS
                pool = (MX.test_entries() if mux else []) + (SS.entries(cam, camh) if shots else [])
            paint = None
            if fly:
                import lander_panel as PN
                paint = lambda out: PN.paint(out, *PN.panel(cam))
                import lander_plume as PL
                plume = (PL.canvas(cam["plume"], below, SH.cover), PL.sprite_y(below), PL.colours())
            want = SH.screen_image(img, screen, cam["yaw"], cam["tilt"], below if fly else SH.BELOW, plume,
                                   SH.cover if fly else None, pool, paint)

        else:
            colours = L.colour_image(img, screen)
            want = [[colours[y // 2][x // 2] for x in range(320)] for y in range(200)]
        bad, ox, oy, seen = compare(shot, want)
        if bad:
            from collections import Counter
            rows = read_png(shot)
            votes = {}
            for y in range(200):
                for x in range(320):
                    votes.setdefault(want[y][x], Counter())[rows[oy + y][ox + x]] += 1
            usual = {c: v.most_common(1)[0][0] for c, v in votes.items()}
            wrong = [(y, x) for y in range(200) for x in range(320) if usual[want[y][x]] != rows[oy + y][ox + x]]
            print("    wrong pixels: lines %d..%d, x %d..%d; first: %s" % (
                min(y for y, _ in wrong), max(y for y, _ in wrong), min(x for _, x in wrong), max(x for _, x in wrong),
                wrong[:8]))
        print("frame %d (%s, buffer %s): display at (%d,%d), %d wrong pixels, %d colours"
              % (n, "V2" if cells else "V1", "AB"[shown & 1], ox, oy, bad, len(seen)))
        failed = failed or bad != 0
    if failed:
        sys.exit("VICE output differs from the reference")
    print("OK")


if __name__ == "__main__":
    main()
