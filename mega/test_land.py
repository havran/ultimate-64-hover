"""py65 check of mega/land.asm against mega/ref_land.py.

    python mega\\test_land.py            all checks
    python mega\\test_land.py --quick

1. single pictures: random places, camera heights, headings and tilts, every byte;
2. flights: the joystick (joyinj) over many pictures, the buffer after each, with the cycles of
   the two phases;
3. the whole program with a fake raster: every picture shown must be a complete one and the display
   must never fall into clearing and filling.
The display itself is engine.asm, checked by test_wide.py. The height map lies under the I/O:
the harness banks $d000-$dfff by $01.
"""
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
sys.path.insert(0, HERE)
import run_test as T  # noqa: E402
import gen_land  # noqa: E402
import ref_land as G  # noqa: E402
import test_wide as TW  # noqa: E402

L, SH = G.L, G.SH
LINE, IRQLINE = 3969, 52
FREE = TW.FREE
UP, DOWN, LEFT, RIGHT, FIRE = 1, 2, 4, 8, 16


def assemble(name, **defines):
    gen_land.main()
    prg, lbl = os.path.join(HERE, name + ".prg"), os.path.join(HERE, name + ".lbl")
    cmd = [T.ASM, "-a", "-q", os.path.join(HERE, "land.asm"), "-o", prg, "-l", lbl]
    for key, value in defines.items():
        cmd += ["-D", "%s=%d" % (key, value)]
    subprocess.run(cmd, check=True)
    labels = {}
    for line in open(lbl):
        key, _, value = line.partition("=")
        value = value.strip()
        if value.startswith("$"):
            labels[key.strip()] = int(value[1:], 16)
        elif value.isdigit():
            labels[key.strip()] = int(value)
    return prg, labels


class Banked(list):
    """64 KB with the I/O at $d000-$dfff only while $01 shows it, RAM under it otherwise."""

    def __init__(self):
        super().__init__([0] * 0x10000)
        self.io = [0] * 0x1000
        list.__setitem__(self, 1, 0x37)

    def _io(self, a):
        bank = list.__getitem__(self, 1)
        return isinstance(a, int) and 0xD000 <= a < 0xE000 and bank & 3 and bank & 4

    def __getitem__(self, a):
        return self.io[a - 0xD000] if self._io(a) else list.__getitem__(self, a)

    def __setitem__(self, a, v):
        if self._io(a):
            self.io[a - 0xD000] = v
        else:
            list.__setitem__(self, a, v)


def machine_of(prg, labels):
    """run_test.Machine with the banking."""
    machine = T.Machine.__new__(T.Machine)
    machine.labels, machine.mpu, machine.cycles_by_pc = labels, T.MPU(memory=Banked()), None
    machine.mem = machine.mpu.memory
    with open(prg, "rb") as f:
        data = f.read()
    load = data[0] | data[1] << 8
    machine.mem[load:load + len(data) - 2] = list(data[2:])
    machine.mpu.pc = 0x080D
    return machine


def build():
    machine = machine_of(*assemble("land_test", TEST=1))
    machine.run_to(machine.labels["main_loop"])
    return machine


def expected(state, stats=None):
    return G.H_buffer(G.picture(state, stats=stats))


def put(machine, state):
    mem, labels = machine.mem, machine.labels
    for name, value in (("camx", state["x"]), ("camz", state["z"])):
        mem[labels[name]], mem[labels[name] + 1] = value & 255, value >> 8
    mem[labels["camhv"]] = state["h"]
    mem[labels["c_yaw"]], mem[labels["c_tilt"]] = state["yaw"], state["tilt"]
    mem[labels["velx"]], mem[labels["velz"]] = state["vx"] & 255, state["vz"] & 255


def poses(count):
    machine = build()
    labels = machine.labels
    rnd = random.Random(5)
    for n in range(count):
        state = G.start()
        state["x"], state["z"] = rnd.randrange(65536), rnd.randrange(65536)
        if n % 4 == 0:                              # around the pad
            state["x"] = (L.PADX * 256 + rnd.randrange(-1200, 1800)) & 65535
            state["z"] = (L.PADZ * 256 + rnd.randrange(-2400, 600)) & 65535
        state["h"] = rnd.choice((L.CAMH_MIN, L.CAMH_MAX, rnd.randrange(L.CAMH_MIN, L.CAMH_MAX + 1)))
        state["yaw"], state["tilt"] = rnd.randrange(256), rnd.randrange(0, SH.TILTMAX + 1, SH.TSTEP)
        # past the two steps of this picture: stand still and keep the pose
        machine.mem[labels["joyinj"]] = 0xFF
        want = G.advance(state, 0)
        put(machine, state)
        machine.run_to(labels["frame_done"])
        TW.compare(TW.buffer(machine), expected(want), "pose %d %s" % (n, want))
    print("poses: %d pictures exact (place, height, heading, tilt)" % count)


def flight(pictures, seed):
    """A flight by random joystick moves."""
    machine = build()
    labels = machine.labels
    rnd = random.Random(seed)
    state, joy = G.start(), 0
    one, two, records = [], [], 0
    for n in range(pictures):
        if n % 12 == 0:
            joy = rnd.choice((0, UP, DOWN, LEFT, RIGHT, UP | RIGHT, UP | LEFT, DOWN | LEFT, FIRE | UP, FIRE | DOWN,
                              UP, UP))
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        state = G.advance(state, joy)
        one.append(machine.run_to(labels["phase2"]))
        two.append(machine.run_to(labels["frame_done"]))
        stats = dict(polygons=0, rows=0, bytes=0, records=0)
        TW.compare(TW.buffer(machine), expected(state, stats), "flight %d picture %d %s" % (seed, n, state))
        records = max(records, stats["records"])
    print("flight %d: %d pictures exact, at most %d spans in a row (32 fit)" % (seed, pictures, records))
    for name, v in (("phase 1 (world, edges, lists)", one), ("phase 2 (clear and fill)", two)):
        print("    %-30s min %d avg %d max %d" % (name, min(v), sum(v) // len(v), max(v)))
    print("    free between two displays about %d" % FREE)
    assert records <= 32 and max(two) < FREE
    return max(one), max(two)


def whole_program(pictures, phase, joy):
    """The real build flown with a held joystick, the display interrupt cutting into it."""
    prg, labels = assemble("land")
    machine = machine_of(prg, labels)
    mem, mpu = machine.mem, machine.mpu
    want = {bytes(v for row in [[0] * G.W for _ in range(G.H)] for v in row): -1}
    state = G.start()
    for n in range(pictures):
        state = G.advance(state, joy)
        want[bytes(v for row in G.picture(state) for v in row)] = n
    flag, inside, writes, shown, last = False, False, [], [], phase
    drawing, longest, cut, held = None, 0, 0, False
    videoframes = 2 * pictures
    while len(shown) < videoframes:
        now = mpu.processorCycles // LINE + phase
        while last < now:
            last += 1
            if last % 312 == IRQLINE:
                flag = True
        assert now < phase + 312 * (videoframes + 8), "no picture any more: shown %s" % shown
        # the VIC's registers are there whatever $01 shows: read them past the banking
        if flag and not mpu.p & 4 and mem.io[0x01A] & 1 and not inside:
            for byte in (mpu.pc >> 8, mpu.pc & 0xFF, mpu.p & ~0x10 & 0xFF):
                mem[0x100 + mpu.sp] = byte
                mpu.sp = (mpu.sp - 1) & 0xFF
            mpu.p |= 4
            mpu.pc = mem[0xFFFE] | mem[0xFFFF] << 8
            mpu.processorCycles += 7
            inside, writes = True, []
            cut += drawing is not None
        pc = mpu.pc
        if not inside:
            if pc == labels["main_loop"] and not held:
                mem[labels["joyinj"]], held = ~joy & 0xFF, True
            if pc == labels["phase2"] and drawing is None:
                drawing = mpu.processorCycles
            elif pc == labels["frame_done"] and drawing is not None:
                longest, drawing = max(longest, mpu.processorCycles - drawing), None
        op = mem[pc]
        if op in (0xCC, 0xAD):
            at = mem[pc + 1] | mem[pc + 2] << 8
            line = ((mpu.processorCycles + 3) // LINE + phase) % 312
            if at == 0xD012:
                mem[0xD012] = line & 0xFF
            elif at == 0xD011:
                mem[0xD011] = 0x0B | (line >= 256) << 7
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD019 and mpu.a & 1:
            flag = False
        if inside and op in (0x8D, 0x8E) and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append((mpu.a if op == 0x8D else mpu.x) & 15)
        mpu.step()
        if inside and op == 0x40:
            inside = False
            got = bytes(v for i, v in enumerate(writes[1:-1]) if i % (G.W + 1) != G.W)
            assert got in want, "video frame %d shows no complete picture of the flight" % len(shown)
            shown.append(want[got])
    empty = shown.count(-1)
    seen = shown[empty:]
    runs = [seen.count(t) for t in sorted(set(seen))]
    print("whole program, raster from line %d: %s" % (phase, shown))
    print("    longest clear and fill %d cycles; the display fell into it %d times; video frames a picture %s"
          % (longest, cut, sorted(set(runs[1:-1]))))
    assert cut == 0 and seen == sorted(seen) and set(runs[1:-1]) == {2}, (cut, runs)


def main():
    quick = "--quick" in sys.argv
    poses(12 if quick else 300)
    flight(24 if quick else 200, 1)
    if not quick:
        flight(200, 2)
    whole_program(5 if quick else 12, 0, UP | RIGHT)
    print("OK")


if __name__ == "__main__":
    main()
