"""py65 check of mega/ships.asm against mega/ref_ships.py.

    python mega\\test_ships.py            all checks
    python mega\\test_ships.py --quick

1. the fill: polygons (on and off screen) through draw_polyn, every byte of the buffer;
2. animation frames of the scene and random single ships;
3. the raster interrupt: what it writes to $D020 and when (CPU side only, as test_proto.py);
4. the whole program (not the TEST build) with a fake raster that interrupts it: every video frame
   must show the next picture of the animation.
"""
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
sys.path.insert(0, HERE)
import run_test as T  # noqa: E402  (sets up the py65 and ref paths)
import run_ship_test as ST  # noqa: E402
import gen_mega  # noqa: E402
import ref_ships as M  # noqa: E402

S = M.S
LINE, TOPLINE, PHASE = 3969, 59, 250
ROWBYTES = 80
NOBJ = 5        # as in ships.asm


def build(nobj=3):
    gen_mega.main()
    prg, lbl = os.path.join(HERE, "ships_test.prg"), os.path.join(HERE, "ships_test.lbl")
    subprocess.run([T.ASM, "-a", "-q", os.path.join(HERE, "ships.asm"), "-D", "TEST=1", "-D", "NOBJ=%d" % nobj,
                    "-o", prg, "-l", lbl], check=True)
    labels = {}
    for line in open(lbl):
        name, _, value = line.partition("=")
        value = value.strip()
        if value.startswith("$"):
            labels[name.strip()] = int(value[1:], 16)
        elif value.isdigit():
            labels[name.strip()] = int(value)
    return T.Machine(prg, labels)


def buffer(machine):
    base = machine.mem[T.BACKHI] << 8
    return [bytes(machine.mem[base + y * 128:base + y * 128 + ROWBYTES]) for y in range(M.ROWS)]


def compare(got, want, what):
    for y in range(M.ROWS):
        if got[y] != want[y]:
            bad = [k for k in range(ROWBYTES) if got[y][k] != want[y][k]]
            raise AssertionError("%s: row %d differs in bytes %s, got %s want %s"
                                 % (what, y, bad[:8], [hex(got[y][k]) for k in bad[:8]],
                                    [hex(want[y][k]) for k in bad[:8]]))


def fill_cases(count):
    machine = build(1)
    machine.run_to(machine.labels["main_loop"])
    mem, mpu, labels = machine.mem, machine.mpu, machine.labels
    hull = [i for i, f in enumerate(S.FACES) if f[2] is None]
    decal = [i for i, f in enumerate(S.FACES) if f[2] is not None]
    rnd = random.Random(3)
    cases = list(ST.polygon_cases(count))
    # every left and right edge parity and short span, at both ends of the screen
    for left in list(range(0, 6)) + list(range(154, 160)):
        for width in range(1, 6):
            right = min(160, left + width)
            cases.append(([(left, 10), (right, 10), (right, 14), (left, 14)], 7))
    for n, (pts, level) in enumerate(cases):
        ship, is_decal = rnd.randrange(8), n % 7 == 3
        base = mem[T.BACKHI] << 8
        mem[base:base + M.ROWS * 128] = [0] * (M.ROWS * 128)
        mem[labels["pfirst"]], mem[labels["plimit"]] = 0, len(pts)
        mem[labels["face_index"]:labels["face_index"] + len(pts)] = range(len(pts))
        mem[T.LEVEL] = level
        mem[labels["obj"]], mem[labels["fidx"]] = ship, (decal if is_decal else hull)[0]
        for i, (x, y) in enumerate(pts):
            mem[labels["scrxlo"] + i], mem[labels["scrxhi"] + i] = x & 255, (x >> 8) & 255
            mem[labels["scrylo"] + i], mem[labels["scryhi"] + i] = y & 255, (y >> 8) & 255
        mpu.sp = 0xFD
        mem[0x01FE], mem[0x01FF] = 0xFF, 0x03          # return to $0400
        mpu.pc = labels["draw_polyn"]
        machine.run_to(0x0400)
        img = M.blank()
        M.draw_poly(img, pts, M.DECAL if is_decal else ship, level)
        compare(buffer(machine), M.buffer(img), "polygon %s level %d ship %d" % (pts, level, ship))
        rest = [mem[base + y * 128 + x] for y in range(M.ROWS) for x in range(ROWBYTES, 128)]
        assert not any(rest), ("written outside a row", pts)
        # the rows below the screen, up to the end of the buffer's last page
        assert not any(mem[base + M.ROWS * 128:base + M.ROWS * 128 + 512]), ("written below the screen", pts)
    print("fill: %d polygons exact" % len(cases))


def frame(machine, poses, ids, what, poke=False):
    labels, mem = machine.labels, machine.mem
    cycles = 0
    for angles, pos in poses:
        cycles += machine.run_to(labels["object_ready"])
        if poke:
            mem[T.ANG:T.ANG + 3] = list(angles)
            for axis, name in enumerate(("posx", "posy", "posz")):
                mem[labels[name]], mem[labels[name] + 1] = pos[axis] & 255, (pos[axis] >> 8) & 255
        cycles += machine.run_to(labels["object_done"])
    cycles += machine.run_to(labels["frame_done"])
    compare(buffer(machine), M.buffer(M.render(poses, ids)), what)
    return cycles


def whole_program(videoframes, phase):
    """The real build: its setup, the interrupt cutting into the rendering, the buffer flips. The raster
    starts in line `phase`; the VIC's raster flag is modelled: set when line TOPLINE - 2 begins, cleared
    by a write to $D019, and the interrupt is taken whenever it is set and allowed."""
    gen_mega.main()
    prg, lbl = os.path.join(HERE, "ships.prg"), os.path.join(HERE, "ships.lbl")
    subprocess.run([T.ASM, "-a", "-q", os.path.join(HERE, "ships.asm"), "-o", prg, "-l", lbl], check=True)
    machine = T.Machine(prg, {})
    mem, mpu = machine.mem, machine.mpu
    pictures = [M.blank()] + [M.frame(NOBJ, t) for t in range(videoframes)]
    want = [[v for row in p for v in row] for p in pictures]
    flag, inside, writes, shown, last = False, False, [], [], phase
    while len(shown) < videoframes:
        now = mpu.processorCycles // LINE + phase
        while last < now:
            last += 1
            if last % 312 == TOPLINE - 2:
                flag = True
        assert now < phase + 312 * (videoframes + 4), "no picture any more: shown %s" % shown
        if flag and not mpu.p & 4 and mem[0xD01A] & 1 and not inside:
            for byte in (mpu.pc >> 8, mpu.pc & 0xFF, mpu.p & ~0x10 & 0xFF):
                mem[0x100 + mpu.sp] = byte
                mpu.sp = (mpu.sp - 1) & 0xFF
            mpu.p |= 4
            mpu.pc = mem[0xFFFE] | mem[0xFFFF] << 8
            mpu.processorCycles += 7
            inside, writes = True, []
        pc = mpu.pc
        op = mem[pc]
        if op == 0xEC and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD012:
            mem[0xD012] = now % 312 & 0xFF
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD019 and mpu.a & 1:
            flag = False
        if inside and op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append(mpu.a & 15)
        mpu.step()
        if inside and op == 0x40:                   # rti: one picture is out
            inside = False
            got = [v for i, v in enumerate(writes[:-1]) if i % 161 != 160]
            rows = [v for line in range(0, 2 * M.ROWS, 2) for v in got[line * M.W:(line + 1) * M.W]]
            assert rows == [v for line in range(1, 2 * M.ROWS, 2) for v in got[line * M.W:(line + 1) * M.W]]
            assert rows in want, "video frame %d shows no picture of the animation" % len(shown)
            shown.append(want.index(rows) - 1)      # -1: the empty buffer of the start
    empty = shown.count(-1)
    assert empty <= 2 and shown[empty:] == list(range(videoframes - empty)), shown
    print("whole program, raster starting in line %d: %d empty, then a new exact picture every video frame (%d)"
          % (phase, empty, videoframes - empty))


def scene_cases(frames, poses_count):
    machine = build(NOBJ)
    cycles = []
    for t in range(frames):
        order = S.draw_order(NOBJ, t)
        cycles.append(frame(machine, [S.state(i, t) for i in order], order, "frame %d" % t))
    print("scene: %d animation frames of %d ships exact" % (frames, NOBJ))
    avg, worst = sum(cycles) // len(cycles), max(cycles)
    free = LINE * (312 - 2 * M.ROWS - 3)        # outside the picture and the interrupt's lead in
    print("    cycles a frame: min %d avg %d max %d (py65, with the clear); free in a PAL frame about %d"
          % (min(cycles), avg, worst, free))
    machine = build(1)
    rnd = random.Random(11)
    for n in range(poses_count):
        near = n % 2 == 0
        z = rnd.randrange(260, 340) if near else rnd.randrange(260, 920)
        reach = 170 if near else 400
        pose = (tuple(rnd.randrange(256) for _ in range(3)),
                (rnd.randrange(-reach, reach + 1), rnd.randrange(-reach, reach + 1), z))
        frame(machine, [pose], [0], "pose %s" % (pose,), poke=True)
    print("scene: %d random positions and orientations of one ship exact" % poses_count)


def interrupt_case():
    machine = build(3)
    machine.run_to(machine.labels["main_loop"])
    mem, mpu, labels = machine.mem, machine.mpu, machine.labels
    rnd = random.Random(2)
    front = 0x40
    img = [[rnd.randrange(16) for _ in range(M.W)] for _ in range(M.ROWS)]
    for y, row in enumerate(M.buffer(img)):
        mem[front * 256 + y * 128:front * 256 + y * 128 + ROWBYTES] = list(row)
    mem[labels["front"]] = front
    mpu.sp = 0xFA
    mem[0x01FB], mem[0x01FC], mem[0x01FD] = 0x20, 0x00, 0x04     # P, return to $0400
    mpu.a, mpu.x, mpu.y = 1, 2, 3
    mpu.pc = labels["irq"]
    mpu.processorCycles = 0
    writes = []
    while mpu.pc != 0x0400:
        pc = mpu.pc
        op = mem[pc]
        if op == 0xEC and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD012:
            mem[0xD012] = (mpu.processorCycles // LINE + TOPLINE - 2) % 312 & 0xFF
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append((mpu.processorCycles + 4, mpu.a & 15, mpu.a))
        mpu.step()
        assert mpu.processorCycles < 200 * LINE, "the interrupt did not return"
    lines = 2 * M.ROWS
    assert len(writes) == lines * 161 + 1, len(writes)
    assert (mpu.a, mpu.x, mpu.y, mpu.sp) == (1, 2, 3, 0xFD), "registers not restored"
    for i in range(lines):
        part = writes[161 * i:161 * i + 161]
        assert [v for _, v, _ in part[:160]] == img[i // 2], ("line", i)
        gaps = [part[k + 1][0] - part[k][0] for k in range(160)]
        assert gaps == [15 if k & 3 == 3 and k < 159 else 16 for k in range(159)] + [15], ("spacing in line", i, gaps)
    starts = [writes[161 * i][0] for i in range(lines)]
    assert set(b - a for a, b in zip(starts, starts[1:])) == {LINE}, set(b - a for a, b in zip(starts, starts[1:]))
    first = TOPLINE - 2 + starts[0] // LINE
    print("interrupt: %d lines exact, %d cycles apart, first pixel in raster line %d, cycle %d of it (+- 7 of the wait)"
          % (lines, LINE, first, starts[0] % LINE))
    assert first == TOPLINE and 1040 <= starts[0] % LINE <= 1072, (first, starts[0] % LINE)
    print("    it ends %d cycles (%.1f lines) after it began" % (mpu.processorCycles, mpu.processorCycles / LINE))


def main():
    quick = "--quick" in sys.argv
    fill_cases(100 if quick else 700)
    scene_cases(20 if quick else 256, 30 if quick else 600)
    interrupt_case()
    for phase in (0, 30, 100, 250):
        whole_program(6 if quick else 16, phase)
    print("OK")


if __name__ == "__main__":
    main()
