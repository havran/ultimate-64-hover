"""py65 check of mega/shires.asm against mega/ref_shires.py.

    python mega\\test_shires.py            all checks
    python mega\\test_shires.py --quick

1. the fill: polygons through draw_polyn, every byte of the buffer;
2. animation frames (the two buffers in turn, so what was drawn before must be rubbed out) and
   random single ships;
3. the raster interrupt: what it writes to $D020 and when, whatever cycle it starts on;
4. the whole program with a fake raster and the VIC's raster flag, at one and two frames a picture.
(py65 knows nothing of the VIC or the Ultimate: where the colours land only the real machine shows.)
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
import run_ship_test as ST  # noqa: E402
import gen_shires  # noqa: E402
import ref_shires as H  # noqa: E402

S, M = H.S, H.M
LINE, TOPLINE, IRQLINE = 3969, 59, 52
ROWBYTES = 128
NOBJ = 5


def assemble(name, **defines):
    gen_shires.main()
    prg, lbl = os.path.join(HERE, name + ".prg"), os.path.join(HERE, name + ".lbl")
    cmd = [T.ASM, "-a", "-q", os.path.join(HERE, "shires.asm"), "-o", prg, "-l", lbl]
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


def build(nobj=NOBJ):
    machine = T.Machine(*assemble("shires_test", TEST=1, NOBJ=nobj))
    machine.run_to(machine.labels["main_loop"])     # tables copied, buffers cleared, slopes built
    machine.started = True
    return machine


def buffer(machine):
    base = machine.mem[T.BACKHI] << 8
    return [bytes(machine.mem[base + y * ROWBYTES:base + (y + 1) * ROWBYTES]) for y in range(H.H)]


def compare(got, want, what):
    for y in range(H.H):
        if got[y] != want[y]:
            bad = [k for k in range(ROWBYTES) if got[y][k] != want[y][k]]
            raise AssertionError("%s: row %d differs in %d bytes from %d, got %s want %s"
                                 % (what, y, len(bad), bad[0], [hex(got[y][k]) for k in bad[:8]],
                                    [hex(want[y][k]) for k in bad[:8]]))


def fill_cases(count):
    machine = build(1)
    mem, mpu, labels = machine.mem, machine.mpu, machine.labels
    hull = [i for i, f in enumerate(S.FACES) if f[2] is None]
    decal = [i for i, f in enumerate(S.FACES) if f[2] is not None]
    rnd = random.Random(3)
    cases = [([(x * 8 // 5, y * 3 // 2) for x, y in pts], level) for pts, level in ST.polygon_cases(count)]
    for left in list(range(0, 6)) + list(range(248, 256)):     # every edge parity at both ends
        for width in range(1, 6):
            right = min(256, left + width)
            cases.append(([(left, 10), (right, 10), (right, 14), (left, 14)], 7))
    cases.append(([(0, 0), (256, 0), (256, 152), (0, 152)], 8))
    cases.append(([(-900, -900), (900, -900), (900, 900), (-900, 900)], 9))
    for n, (pts, level) in enumerate(cases):
        ship, is_decal = rnd.randrange(8), n % 7 == 3
        base = mem[T.BACKHI] << 8
        mem[base:base + H.H * ROWBYTES] = [0] * (H.H * ROWBYTES)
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
        img = H.blank()
        H.draw_poly(img, pts, M.DECAL if is_decal else ship, level)
        compare(buffer(machine), H.buffer(img), "polygon %s level %d ship %d" % (pts, level, ship))
    print("fill: %d polygons exact" % len(cases))


def frame(machine, poses, ids, what, poke=False):
    labels, mem = machine.labels, machine.mem
    cycles = 0
    if not machine.started:
        cycles += machine.run_to(labels["main_loop"])
    machine.started = False
    for angles, pos in poses:
        cycles += machine.run_to(labels["object_ready"])
        if poke:
            mem[T.ANG:T.ANG + 3] = list(angles)
            for axis, name in enumerate(("posx", "posy", "posz")):
                mem[labels[name]], mem[labels[name] + 1] = pos[axis] & 255, (pos[axis] >> 8) & 255
        cycles += machine.run_to(labels["object_done"])
    cycles += machine.run_to(labels["frame_done"])
    compare(buffer(machine), H.buffer(H.render(poses, ids)), what)
    return cycles


def scene_cases(frames, poses_count, free):
    machine = build()
    cycles = []
    for t in range(frames):
        order = S.draw_order(NOBJ, t)
        cycles.append(frame(machine, [S.state(i, t) for i in order], order, "frame %d" % t))
    print("scene: %d animation frames of %d ships exact" % (frames, NOBJ))
    print("    cycles a picture (clear and draw): min %d avg %d max %d; free in a PAL frame about %d; over it: %d of %d"
          % (min(cycles), sum(cycles) // len(cycles), max(cycles), free, sum(c > free for c in cycles), frames))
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
    machine = build()
    mem, mpu, labels = machine.mem, machine.mpu, machine.labels
    rnd = random.Random(2)
    front = 0x38
    img = [[rnd.randrange(16) for _ in range(H.W)] for _ in range(H.H)]
    for y, row in enumerate(H.buffer(img)):
        mem[front * 256 + y * ROWBYTES:front * 256 + (y + 1) * ROWBYTES] = list(row)

    def run(start, phase=8):
        """One interrupt starting at cycle `start` of raster line IRQLINE."""
        mem[labels["front"]], mem[labels["kfront"]], mem[labels["phase"]] = front, front, phase
        mpu.sp = 0xFA
        mem[0x01FB], mem[0x01FC], mem[0x01FD] = 0x20, 0x00, 0x04     # P, return to $0400
        mpu.a, mpu.x, mpu.y = 1, 2, 3
        mpu.pc = labels["irq"]
        mpu.processorCycles = IRQLINE * LINE + start
        writes = []
        while mpu.pc != 0x0400:
            pc = mpu.pc
            op = mem[pc]
            if op in (0xCC, 0xAD):
                at = mem[pc + 1] | mem[pc + 2] << 8
                now = (mpu.processorCycles + 3) // LINE % 312
                if at == 0xD012:
                    mem[0xD012] = now & 0xFF
                elif at == 0xD011:
                    mem[0xD011] = 0x0B | (now >= 256) << 7
            if op in (0x8D, 0x8E) and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
                writes.append((mpu.processorCycles + 4, (mpu.a if op == 0x8D else mpu.x) & 15))
            mpu.step()
            assert mpu.processorCycles < (IRQLINE + 200) * LINE, "the interrupt did not return"
        assert (mpu.a, mpu.x, mpu.y, mpu.sp) == (1, 2, 3, 0xFD), "registers not restored"
        return writes

    writes = run(20)
    assert len(writes) == H.H * (H.W + 1) + 1, len(writes)
    for y in range(H.H):
        part = writes[y * (H.W + 1):(y + 1) * (H.W + 1)]
        got = [v for _, v in part[:H.W]]
        assert got == img[y], ("row", y, [(x, got[x], img[y][x]) for x in range(H.W) if got[x] != img[y][x]][:5])
        gaps = [part[p][0] - part[p - 1][0] for p in range(1, H.W + 1)]
        assert gaps == [7 if p % 8 == 0 else 8 for p in range(1, H.W + 1)], ("spacing in row", y, gaps[:20])
    starts = [writes[y * (H.W + 1)][0] for y in range(H.H)]
    assert set(b - a for a, b in zip(starts, starts[1:])) == {LINE}, sorted(set(b - a for a, b in zip(starts, starts[1:])))
    first = (starts[0] // LINE, starts[0] % LINE)
    end = mpu.processorCycles / LINE
    print("interrupt: %d x %d exact, 8 / 7 cycles a pixel, lines %d apart; first pixel in line %d, cycle %d; ends in line %.1f"
          % (H.W, H.H, LINE, first[0], first[1], end))
    assert first == (TOPLINE, 1318), first
    seen = set()
    for start in list(range(0, 16)) + [200, 1000]:
        w = run(start)
        seen.add((w[0][0] // LINE, w[0][0] % LINE))
    assert seen == {first}, seen
    print("    the same cycle for %d different entry cycles of the interrupt" % 18)


def whole_program(videoframes, phase, hold):
    """The real build with the interrupt cutting into it, as in test_ships.py."""
    prg, labels = assemble("shires")
    machine = T.Machine(prg, labels)
    mem, mpu = machine.mem, machine.mpu
    want = {bytes(v for row in H.blank() for v in row): -1}
    for t in range(videoframes):
        want[bytes(v for row in H.frame(NOBJ, t) for v in row)] = t
    flag, inside, writes, shown, last, holding = False, False, [], [], phase, False
    while len(shown) < videoframes:
        now = mpu.processorCycles // LINE + phase
        while last < now:
            last += 1
            if last % 312 == IRQLINE:
                flag = True
        assert now < phase + 312 * (videoframes + 6), "no picture any more: shown %s" % shown
        if flag and not mpu.p & 4 and mem[0xD01A] & 1 and not inside:
            for byte in (mpu.pc >> 8, mpu.pc & 0xFF, mpu.p & ~0x10 & 0xFF):
                mem[0x100 + mpu.sp] = byte
                mpu.sp = (mpu.sp - 1) & 0xFF
            mpu.p |= 4
            mpu.pc = mem[0xFFFE] | mem[0xFFFF] << 8
            mpu.processorCycles += 7
            inside, writes = True, []
        pc = mpu.pc
        if pc == labels["main_loop"] and not holding:       # the program has set hold to 1 by now
            mem[labels["hold"]], holding = hold, True
        op = mem[pc]
        if op in (0xCC, 0xAD):
            at = mem[pc + 1] | mem[pc + 2] << 8
            if at == 0xD012:
                mem[0xD012] = ((mpu.processorCycles + 3) // LINE + phase) % 312 & 0xFF
            elif at == 0xD011:
                mem[0xD011] = 0x0B | (((mpu.processorCycles + 3) // LINE + phase) % 312 >= 256) << 7
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD019 and mpu.a & 1:
            flag = False
        if inside and op in (0x8D, 0x8E) and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append((mpu.a if op == 0x8D else mpu.x) & 15)
        mpu.step()
        if inside and op == 0x40:
            inside = False
            got = bytes(v for i, v in enumerate(writes[:-1]) if i % (H.W + 1) != H.W)
            assert got in want, "video frame %d shows no picture of the animation" % len(shown)
            shown.append(want[got])
    empty = shown.count(-1)
    pictures = shown[empty:]
    runs = [pictures.count(t) for t in sorted(set(pictures))]
    print("whole program, hold %d, raster from line %d: %s" % (hold, phase, shown))
    assert empty <= 3 and pictures == sorted(pictures) and sorted(set(pictures)) == list(range(len(runs))), shown
    return runs


def main():
    quick = "--quick" in sys.argv
    free = LINE * (312 - 159)
    fill_cases(60 if quick else 700)
    scene_cases(12 if quick else 256, 20 if quick else 400, free)
    interrupt_case()
    for hold in (1, 2):
        for phase in (0, 100):
            runs = whole_program(8 if quick else 14, phase, hold)
            print("    video frames a picture:", sorted(set(runs[1:-1])))
            assert min(runs[:-1]) >= hold, runs
    print("OK")


if __name__ == "__main__":
    main()
