"""py65 check of mega/hires.asm: every write to $D020, its value and its cycle.

    python mega\\test_hires.py

The raster is a function of the cycle counter (a line = 3969 cycles). The program is started at
several cycle offsets: the raster lock must put the first pixel on the same cycle every time.
(CPU side only; where the colour lands on the screen only the real machine shows.)
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.join(ROOT, "tools", "py65"))
sys.path.insert(0, HERE)
from py65.devices.mpu6502 import MPU  # noqa: E402
import gen_hires  # noqa: E402

LINE, TOPLINE = 3969, 59
W, H = gen_hires.W, gen_hires.H


def build():
    gen_hires.main()
    subprocess.run([os.path.join(ROOT, "tools", "64tass", "64tass.exe"), "-a", "-q", os.path.join(HERE, "hires.asm"),
                    "-o", os.path.join(HERE, "hires.prg"), "-l", os.path.join(HERE, "hires.lbl")], check=True)
    labels = {}
    for line in open(os.path.join(HERE, "hires.lbl")):
        m = re.match(r"\s*(\w+)\s*=\s*\$([0-9a-fA-F]+)", line)
        if m:
            labels[m.group(1)] = int(m.group(2), 16)
    return labels


def run(labels, offset, phase=0):
    """Run until one picture is out; offset moves the start against the raster."""
    mpu = MPU()
    mem = mpu.memory
    data = open(os.path.join(HERE, "hires.prg"), "rb").read()
    base = data[0] | data[1] << 8
    mem[base:base + len(data) - 2] = list(data[2:])
    mpu.pc = 0x080D
    mpu.processorCycles = offset
    writes, started = [], False
    while True:
        pc = mpu.pc
        op = mem[pc]
        if op in (0xCC, 0xAD):
            at = mem[pc + 1] | mem[pc + 2] << 8
            now = (mpu.processorCycles + 3) // LINE % 312           # read in the last cycle
            if at == 0xD012:
                mem[0xD012] = now & 0xFF
            elif at == 0xD011:
                mem[0xD011] = 0x0B | (now >= 256) << 7
        if pc == labels["frame"]:
            mem[0x39] = phase
            if started:
                return writes
        if pc == labels["line"]:
            started = True
        if op in (0x8D, 0x8E) and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append((mpu.processorCycles + 4, (mpu.a if op == 0x8D else mpu.x) & 15))
        mpu.step()
        assert mpu.processorCycles < offset + 3 * 312 * LINE, "no picture"


def main():
    labels = build()
    pic = gen_hires.picture()
    writes = run(labels, 0)
    assert len(writes) == H * (W + 1), len(writes)
    for y in range(H):
        part = writes[y * (W + 1):(y + 1) * (W + 1)]
        got = [v for _, v in part[:W]]
        assert got == pic[y], ("row", y, [(x, got[x], pic[y][x]) for x in range(W) if got[x] != pic[y][x]][:5])
        assert part[W][1] == 0, "no black after the row"
        gaps = [part[p][0] - part[p - 1][0] for p in range(1, W + 1)]
        assert gaps == [7 if p % 8 == 0 else 8 for p in range(1, W + 1)], ("spacing in row", y, gaps[:20])
    starts = [writes[y * (W + 1)][0] for y in range(H)]
    assert set(b - a for a, b in zip(starts, starts[1:])) == {LINE}, sorted(set(b - a for a, b in zip(starts, starts[1:])))
    first = (starts[0] // LINE % 312, starts[0] % LINE)
    print("picture: %d x %d values exact; 8 cycles a pixel, 7 before every eighth; lines %d apart" % (W, H, LINE))
    print("first pixel: raster line %d, cycle %d of it" % first)
    assert first[0] == TOPLINE, first
    seen = {}
    for offset in range(1, 30):
        w = run(labels, offset)
        seen.setdefault((w[0][0] // LINE % 312, w[0][0] % LINE), []).append(offset)
    print("raster lock: first pixel over 29 start offsets:", sorted(seen))
    assert list(seen) == [first], seen
    at = [run(labels, 0, phase)[0][0] % LINE for phase in (0, 1, 2, 7, 15)]
    print("phase 0, 1, 2, 7, 15: cycle", at)
    assert at == [first[1] - p for p in (0, 1, 2, 7, 15)], at
    print("OK")


if __name__ == "__main__":
    main()
