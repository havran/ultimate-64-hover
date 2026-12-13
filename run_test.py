"""Run the TEST build in py65 and compare every frame with ref/raster.py.

    python run_test.py            all checks
    python run_test.py a          stage A only (PRECALC build)
    python run_test.py b          step B only (6502 transform)
    python run_test.py --profile  cycles by routine
"""
import os
import random
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(ROOT, "tools", "py65"))
sys.path.insert(0, os.path.join(ROOT, "ref"))

from py65.devices.mpu6502 import MPU  # noqa: E402
import raster as R  # noqa: E402
import gen_data  # noqa: E402

ASM = os.path.join(ROOT, "tools", "64tass", "64tass.exe")
BUILD = os.path.join(ROOT, "build")

PAL_FRAME = 63 * 312    # cycles per frame at 1 MHz
NTSC_FRAME = 65 * 263

# zero page addresses, as in main.asm
BACKHI, ANG, SX, SY, FLEVEL, PX, PY, LEVEL = 0x02, 0x04, 0x10, 0x18, 0x20, 0x26, 0x2A, 0x2E


def build(name, source="main.asm", **defines):
    if source == "ship.asm":
        import gen_ship
        gen_ship.main()
    else:
        gen_data.main()
    os.makedirs(BUILD, exist_ok=True)
    prg = os.path.join(BUILD, name + ".prg")
    lbl = os.path.join(BUILD, name + ".lbl")
    cmd = [ASM, "-a", "-q", source, "-o", prg, "-l", lbl]
    for k, v in defines.items():
        cmd += ["-D", "%s=%d" % (k, v)]
    subprocess.run(cmd, cwd=ROOT, check=True)
    labels = {}
    with open(lbl) as f:
        for line in f:
            m = re.match(r"\s*(\w+)\s*=\s*(\$?)([0-9a-fA-F]+)\s*$", line)
            if m:
                labels[m.group(1)] = int(m.group(3), 16 if m.group(2) else 10)
    return prg, labels


class Machine:
    def __init__(self, prg, labels):
        self.labels = labels
        self.mpu = MPU()
        self.mem = self.mpu.memory
        with open(prg, "rb") as f:
            data = f.read()
        load = data[0] | data[1] << 8
        self.mem[load:load + len(data) - 2] = list(data[2:])
        self.mpu.pc = 0x080D
        self.cycles_by_pc = None

    def run_to(self, target, limit=5_000_000):
        mpu = self.mpu
        start = mpu.processorCycles
        prof = self.cycles_by_pc
        while True:
            pc, before = mpu.pc, mpu.processorCycles
            mpu.step()
            if prof is not None:
                prof[pc] = prof.get(pc, 0) + mpu.processorCycles - before
            if mpu.pc == target:
                return mpu.processorCycles - start
            if mpu.processorCycles - start > limit:
                raise RuntimeError("did not reach $%04x, pc=$%04x" % (target, mpu.pc))

    def frame(self, angles=None):
        """Render one frame. Returns (cycles, bitmap of the buffer just drawn)."""
        self.run_to(self.labels["main_loop"])
        if angles is not None:
            self.mem[ANG:ANG + 3] = list(angles)
        cycles = self.run_to(self.labels["frame_done"])
        base = self.mem[BACKHI] << 8
        return cycles, bytes(self.mem[base:base + 8000])

    def geometry(self):
        m = self.mem
        return list(m[SX:SX + 8]), list(m[SY:SY + 8]), list(m[FLEVEL:FLEVEL + 6])


def expect(angles):
    geo = R.geometry(*angles)
    return geo, bytes(R.to_bitmap(R.draw_scene(*geo)))


def diff_report(what, got, want):
    bad = [i for i in range(8000) if got[i] != want[i]]
    return "%s: %d bytes differ, first at offset %d (got $%02x, want $%02x)" % (
        what, len(bad), bad[0], got[bad[0]], want[bad[0]])


def check_frame(machine, what, angles, poke):
    cycles, bitmap = machine.frame(angles if poke else None)
    geo, want = expect(angles)
    got_geo = machine.geometry()
    if got_geo != (list(geo[0]), list(geo[1]), list(geo[2])):
        raise AssertionError("%s: geometry differs\n got  %s\n want %s" % (what, got_geo, geo))
    if bitmap != want:
        raise AssertionError(diff_report(what, bitmap, want))
    return cycles, bitmap


def report(name, cycles):
    avg = sum(cycles) // len(cycles)
    print("  %s: cycles/frame min %d avg %d max %d (py65, 1 MHz, no VIC cycle stealing)"
          % (name, min(cycles), avg, max(cycles)))
    print("  turbo needed for the worst frame: PAL %.1fx, NTSC %.1fx"
          % (max(cycles) / PAL_FRAME, max(cycles) / NTSC_FRAME))


def stage_a():
    print("stage A (PRECALC): rasterizer, clear, double buffer")
    prg, labels = build("cube_precalc_test", TEST=1, PRECALC=1)
    machine = Machine(prg, labels)
    cycles, seen = [], set()
    # two extra frames to cover the wrap around of the table
    for n in range(gen_data.NFRAMES + 2):
        angles = R.frame_angles(n % gen_data.NFRAMES)
        c, bitmap = check_frame(machine, "frame %d" % n, angles, False)
        cycles.append(c)
        seen.add(bitmap)
    assert len(seen) > gen_data.NFRAMES // 2, "frames hardly change: test is vacuous"
    print("  %d frames pixel exact, %d distinct images" % (len(cycles), len(seen)))
    report("stage A", cycles)


def stage_b():
    print("step B: rotation and perspective on the 6502")
    prg, labels = build("cube_test", TEST=1)
    machine = Machine(prg, labels)
    cycles = []
    for n in range(256):
        c, _ = check_frame(machine, "frame %d" % n, R.frame_angles(n), False)
        cycles.append(c)
    print("  256 animation frames: geometry and pixels exact")
    report("animation", cycles)
    rnd = random.Random(7)
    extra = []
    corners = [(a, b, c) for a in (0, 64, 128, 192) for b in (0, 64, 128, 192) for c in (0, 64)]
    randoms = [tuple(rnd.randrange(256) for _ in range(3)) for _ in range(300)]
    for angles in corners + randoms:
        c, _ = check_frame(machine, "angles %s" % (angles,), angles, True)
        extra.append(c)
    print("  %d axis aligned and random orientations: geometry and pixels exact" % len(extra))
    report("random", extra)


def random_quads(count):
    """Arbitrary quads, plus spans inside one byte and full width cases."""
    rnd = random.Random(3)
    yield [(0, 0), (160, 0), (160, 100), (0, 100)], 12
    yield [(1, 1), (2, 1), (2, 3), (1, 3)], 7
    yield [(3, 10), (5, 10), (5, 12), (3, 12)], 5
    yield [(127, 0), (133, 0), (133, 99), (127, 99)], 9
    yield [(0, 0), (160, 1), (0, 2), (0, 1)], 3
    yield [(5, 5), (9, 5), (12, 5), (7, 5)], 8          # zero height
    for i in range(count):
        near = i % 2 == 0
        cx, cy = rnd.randrange(161), rnd.randrange(101)
        def point():
            if near:
                return (max(0, min(160, cx + rnd.randrange(-9, 10))),
                        max(0, min(100, cy + rnd.randrange(-9, 10))))
            return rnd.randrange(161), rnd.randrange(101)
        yield [point() for _ in range(4)], rnd.randrange(1, 13)


def raster_unit(count=600):
    print("rasterizer: arbitrary quads through draw_poly")
    prg, labels = build("cube_test", TEST=1)
    machine = Machine(prg, labels)
    machine.run_to(labels["main_loop"])
    mem, mpu = machine.mem, machine.mpu
    sentinel = 0x0400
    total = 0
    for pts, level in random_quads(count):
        mem[0x6000:0x6000 + 8000] = [0] * 8000
        mem[BACKHI] = 0x60
        mem[PX:PX + 4] = [p[0] for p in pts]
        mem[PY:PY + 4] = [p[1] for p in pts]
        mem[LEVEL] = level
        mpu.sp = 0xFD
        mem[0x01FE], mem[0x01FF] = (sentinel - 1) & 255, (sentinel - 1) >> 8
        mpu.pc = labels["draw_poly"]
        machine.run_to(sentinel)
        img = R.blank()
        R.draw_poly(img, pts, level)
        got, want = bytes(mem[0x6000:0x6000 + 8000]), bytes(R.to_bitmap(img))
        if got != want:
            raise AssertionError(diff_report("quad %s level %d" % (pts, level), got, want))
        total += 1
    print("  %d quads pixel exact" % total)


def fps_overlay():
    print("FPS counter over a rendered frame, and the SPACE key")
    prg, labels = build("cube_fps_test", TEST=1, SHOWFPS=1)
    machine = Machine(prg, labels)
    values = list(range(121)) + [199, 200, 305, 509, 600, 999, 1000, 4000]
    for n, value in enumerate(values):             # no interrupt in the TEST build
        machine.mem[labels["fps"]] = value & 255
        machine.mem[labels["fps"] + 1] = value >> 8
        _, bitmap = machine.frame()
        img = R.draw_scene(*R.geometry(*R.frame_angles(n)))
        R.draw_fps(img, value)
        want = bytes(R.to_bitmap(img))
        if bitmap != want:
            raise AssertionError(diff_report("fps %d" % value, bitmap, want))
    print("  %d values pixel exact" % len(values))
    key_unit(machine)


def key_unit(machine):
    """frame_shown: counts frames, SPACE toggles nosync once per press."""
    mem, mpu, labels = machine.mem, machine.mpu, machine.labels
    for name in ("vbl", "keyframe", "keyheld", "nosync"):
        mem[labels[name]] = 0
    mem[labels["rendered"]], mem[labels["rendered"] + 1] = 0xFF, 0

    def call(vbl, pressed):
        mem[labels["vbl"]] = vbl
        mem[0xDC01] = 0xEF if pressed else 0xFF
        mpu.sp = 0xFD
        mem[0x01FE], mem[0x01FF] = 0xFF, 0x03          # return to $0400
        mpu.pc = labels["frame_shown"]
        machine.run_to(0x0400)
        return mem[labels["nosync"]]

    seen = [call(v, p) for v, p in ((1, False), (2, True), (2, True), (3, True), (4, False), (5, True), (6, False))]
    assert seen == [0, 1, 1, 1, 1, 0, 0], seen
    assert (mem[labels["rendered"]], mem[labels["rendered"] + 1]) == (6, 1), "16 bit frame count"
    print("  SPACE toggles once per press, frame count carries into the high byte")


def selftest():
    """The comparison must fail when the 6502 side is deliberately broken."""
    print("self test: corrupt one dither pattern, expect a mismatch")
    prg, labels = build("cube_test", TEST=1)
    machine = Machine(prg, labels)
    for level in range(13):
        machine.mem[labels["pat_even"] + level] ^= 0x01
    try:
        check_frame(machine, "corrupted", R.frame_angles(0), False)
    except AssertionError as e:
        print("  detected: %s" % e)
        return
    raise AssertionError("corrupted build still passes: the test is vacuous")


GROUPS = [  # (first label, group name), each group runs up to the next label
    ("start", "setup and main loop"), ("clear_back", "clear"), ("advance", "setup and main loop"),
    ("get_frame", "matrix"), ("xform_vertices", "vertex transform"),
    ("light_faces", "cull and light"), ("smul", "multiply (all callers)"),
    ("acc_load", "vertex transform"), ("draw_scene", "polygon setup"), ("edge", "edge walk"),
    ("fill", "row setup"), ("fedge", "masked edge bytes"), ("ffull", "full byte stores: setup"), ("chain", "full byte stores"),
    ("chain_lo", "data"),
]


def profile():
    prg, labels = build("cube_test", TEST=1)
    machine = Machine(prg, labels)
    machine.run_to(labels["main_loop"])
    machine.cycles_by_pc = {}
    frames = 64
    total = 0
    for n in range(frames):
        total += machine.frame()[0]
    starts = sorted((labels[name], group) for name, group in GROUPS)
    sums = {}
    for pc, c in machine.cycles_by_pc.items():
        group = "data"
        for addr, g in starts:
            if pc >= addr:
                group = g
        sums[group] = sums.get(group, 0) + c
    whole = sum(sums.values())
    print("profile over %d frames, avg %d cycles/frame (py65)" % (frames, total // frames))
    for group, c in sorted(sums.items(), key=lambda kv: -kv[1]):
        print("  %-24s %6d cycles/frame %5.1f %%" % (group, c // frames, 100 * c / whole))


def main():
    args = sys.argv[1:]
    if "--profile" in args:
        profile()
        return
    if not args or "a" in args:
        stage_a()
    if not args or "b" in args:
        stage_b()
    if not args:
        raster_unit()
        fps_overlay()
        selftest()
    print("OK")


if __name__ == "__main__":
    main()
