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


def buffer(machine):
    base = machine.labels["BUF"]
    return [bytes(machine.mem[(base + y) << 8:((base + y) << 8) + G.W // 2]) for y in range(G.H)]


def compare(got, want, what):
    for y in range(G.H):
        if got[y] != want[y]:
            bad = [k for k in range(G.W // 2) if got[y][k] != want[y][k]]
            raise AssertionError("%s: row %d differs in %d bytes from %d, got %s want %s"
                                 % (what, y, len(bad), bad[0], [hex(got[y][k]) for k in bad[:8]],
                                    [hex(want[y][k]) for k in bad[:8]]))


def expected(state, stats=None):
    return G.H_buffer(G.picture(state, stats=stats))


FIELDS = (("camx", 2), ("camz", 2), ("f_xfrac", 1), ("f_zfrac", 1), ("f_alt", 2), ("f_vx", 2), ("f_vz", 2),
          ("f_vy", 2), ("c_yaw", 1), ("c_tilt", 1), ("f_mode", 1), ("f_timer", 1), ("f_fuel", 2))
MODES = {G.F.FLYING: "flying", G.F.LANDED: "landed", G.F.CRASHED: "crashed"}


def fields(state):
    """A state as the bytes the program keeps (the timer counts only while crashed)."""
    return {"camx": state["x"] >> 8, "camz": state["z"] >> 8, "f_xfrac": state["x"] & 255,
            "f_zfrac": state["z"] & 255, "f_alt": state["alt"], "f_vx": state["vx"] & 0xFFFF,
            "f_vz": state["vz"] & 0xFFFF, "f_vy": state["vy"] & 0xFFFF, "c_yaw": state["yaw"],
            "c_tilt": state["tilt"], "f_mode": state["mode"], "f_timer": state["timer"], "f_fuel": state["fuel"]}


def put(machine, state):
    want = fields(state)
    for name, size in FIELDS:
        for k in range(size):
            machine.mem[machine.labels[name] + k] = want[name] >> 8 * k & 255


def check_state(machine, state, what):
    want = fields(state)
    for name, size in FIELDS:
        got = sum(machine.mem[machine.labels[name] + k] << 8 * k for k in range(size))
        if name == "f_timer" and state["mode"] != G.F.CRASHED:
            continue
        assert got == want[name], "%s: %s is %d, want %d" % (what, name, got, want[name])


def pose(rnd, n):
    """A random moment of a flight; every third one low over the pad, slow enough to land or not."""
    F = G.F
    state = G.start()
    state["x"], state["z"] = rnd.randrange(1 << 24), rnd.randrange(1 << 24)
    state["mode"] = rnd.choice((F.FLYING, F.FLYING, F.FLYING, F.LANDED, F.CRASHED))
    state["alt"] = rnd.randrange(20 * 256, F.ALT_MAX * 256)
    state["vx"], state["vz"] = rnd.randrange(-900, 901), rnd.randrange(-900, 901)
    state["vy"] = rnd.randrange(-500, 401)
    state["yaw"], state["tilt"] = rnd.randrange(256), rnd.randrange(0, SH.TILTMAX + 1, SH.TSTEP)
    state["timer"] = rnd.choice((1, 2, rnd.randrange(1, F.CRASH_FRAMES)))
    state["fuel"] = rnd.choice((F.FUEL_MAX, rnd.randrange(F.FUEL_MAX + 1), rnd.randrange(8), 0))
    if n % 3 == 0:                              # around the pad, near its ground
        state["x"] = ((F.STARTX << 8) + rnd.randrange(-90000, 90000)) & 0xFFFFFF
        state["z"] = ((F.STARTZ << 8) + rnd.randrange(-90000, 90000)) & 0xFFFFFF
        state["mode"] = F.FLYING
        state["alt"] = F.STARTALT + rnd.randrange(0, 600)
        state["vx"], state["vz"] = rnd.randrange(-300, 301), rnd.randrange(-300, 301)
        state["vy"] = rnd.randrange(-260, 0)
        state["tilt"] = rnd.choice((0, 0, 2, 4, 6, 8))
    if state["mode"] == F.CRASHED:              # (a wreck does not move: only the crash sets this mode)
        state["vx"] = state["vz"] = state["vy"] = 0
    return state


def poses(count):
    machine = build()
    labels = machine.labels
    rnd = random.Random(5)
    seen = {}
    for n in range(count):
        state = pose(rnd, n)
        joy = rnd.choice((0, 0, UP, DOWN, LEFT, RIGHT, FIRE, FIRE | UP, FIRE | LEFT, UP | RIGHT))
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        want = G.advance(state, joy)
        put(machine, state)
        machine.run_to(labels["frame_done"])
        check_state(machine, want, "pose %d %s joy %d" % (n, state, joy))
        compare(buffer(machine), expected(want), "pose %d %s" % (n, want))
        seen[MODES[want["mode"]]] = seen.get(MODES[want["mode"]], 0) + 1
    print("poses: %d pictures and states exact (%s)" % (count, ", ".join("%s %d" % kv for kv in sorted(seen.items()))))


def script(kind, n, state, rnd, held):
    """The joystick for picture n of a flight."""
    if kind == "land":                          # up, then down again gently: fire while sinking too fast
        if n < 14:
            return FIRE
        return FIRE if state["vy"] < -110 else 0
    if kind == "crash":                         # up and let go
        return FIRE if n % 90 < 30 else 0
    if n % 12 == 0:
        return rnd.choice((0, UP, LEFT, RIGHT, FIRE, FIRE, FIRE, FIRE | UP, FIRE | UP, FIRE | LEFT,
                           FIRE | RIGHT, FIRE | DOWN, UP | RIGHT))
    return held


def flight(pictures, seed, kind="random"):
    """A flight by joystick moves from the pad."""
    machine = build()
    labels = machine.labels
    rnd = random.Random(seed)
    state, joy = G.start(), 0
    one, two, records = [], [], 0
    events = {"took off": 0, "landed": 0, "crashed": 0}
    for n in range(pictures):
        joy = script(kind, n, state, rnd, joy)
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        before = state["mode"]
        state = G.advance(state, joy)
        one.append(machine.run_to(labels["phase2"]))
        two.append(machine.run_to(labels["frame_done"]))
        stats = dict(polygons=0, rows=0, bytes=0, records=0)
        check_state(machine, state, "flight %s %d picture %d" % (kind, seed, n))
        compare(buffer(machine), expected(state, stats), "flight %s %d picture %d %s" % (kind, seed, n, state))
        records = max(records, stats["records"])
        if state["mode"] != before:
            key = {G.F.FLYING: "took off", G.F.LANDED: "landed", G.F.CRASHED: "crashed"}[state["mode"]]
            events[key] += 1
    print("flight %s %d: %d pictures and states exact, at most %d spans in a row (32 fit); %s"
          % (kind, seed, pictures, records, ", ".join("%s %d" % kv for kv in events.items())))
    for name, v in (("phase 1 (world, edges, lists)", one), ("phase 2 (clear and fill)", two)):
        print("    %-30s min %d avg %d max %d" % (name, min(v), sum(v) // len(v), max(v)))
    print("    free between two displays about %d" % FREE)
    assert records <= 32 and max(two) < FREE
    return events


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
    events = [flight(40 if quick else 160, 1, "land"), flight(40 if quick else 200, 1, "crash"),
              flight(24 if quick else 200, 1)]
    if not quick:
        events.append(flight(200, 2))
    for key in ("took off", "landed", "crashed"):
        assert any(e[key] for e in events) or quick, "no flight %s" % key
    whole_program(5 if quick else 12, 0, FIRE | UP)
    print("OK")


if __name__ == "__main__":
    main()
