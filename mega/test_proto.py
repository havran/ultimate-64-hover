"""py65 check of mega/proto.asm: the border colour is written with the right value at the right time.

    python mega\\test_proto.py

The raster ($D012 and bit 7 of $D011) is a function of the cycle counter (one line = LINE cycles),
the keys are not pressed. Checked for one picture: 200 lines of 160 writes to $D020, every one with the
colour of the pixel it is for (mega/gen_pattern.py), then one black write; every four pixels 16, 16, 16,
15 cycles apart; the lines start LINE cycles apart; the first pixel comes in raster line FIRST.
(py65 at 1 MHz speed with the CPU's own cycle count: this is the CPU side only. Where the colour lands
on the screen depends on the VIC and the Ultimate, which py65 does not know.)
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "py65"))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from py65.devices.mpu6502 import MPU  # noqa: E402
import gen_pattern  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


def build():
    gen_pattern.main()
    subprocess.run([os.path.join(ROOT, "tools", "64tass", "64tass.exe"), "-a", "-q", os.path.join(HERE, "proto.asm"),
                    "-o", os.path.join(HERE, "proto.prg"), "-l", os.path.join(HERE, "proto.lbl")], check=True)


def labels():
    out = {}
    for line in open(os.path.join(HERE, "proto.lbl")):
        m = re.match(r"\s*(\w+)\s*=\s*\$([0-9a-fA-F]+)", line)
        if m:
            out[m.group(1)] = int(m.group(2), 16)
    return out


LINE = 3969     # CPU cycles in a raster line
FIRST = 51      # as in proto.asm
PHASE = 252     # the raster line at the start: after a picture, where every later frame starts waiting


def run(line_cycles=LINE, patch=None):
    lb = labels()
    mpu = MPU()
    mem = mpu.memory
    data = open(os.path.join(HERE, "proto.prg"), "rb").read()
    base = data[0] | data[1] << 8
    for i, b in enumerate(data[2:]):
        mem[base + i] = b
    if patch:
        patch(mem)
    writes = []

    mpu.pc = 0x080D
    # a fake raster: line = (cycles // line_cycles + PHASE) % 312
    fin = lb["fin"]
    steps = 0
    while True:
        pc = mpu.pc
        op = mem[pc]
        # observe the stores to $D020 (opcode $8D) and the reads of $D012 ($EC cpx abs)
        if op == 0xEC and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD012:
            mem[0xD012] = (mpu.processorCycles // line_cycles + PHASE) % 312 & 0xFF    # the low 8 bits, as the VIC
        if op == 0xAD and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD011:
            mem[0xD011] = 0x0B | ((mpu.processorCycles // line_cycles + PHASE) % 312 >= 256) << 7
        if op == 0xAD and (mem[pc + 1] | mem[pc + 2] << 8) == 0xDC01:
            mem[0xDC01] = 0xFF
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD020:
            writes.append((mpu.processorCycles + 4, mpu.a))     # the write is in the last cycle
        if pc == fin:
            break
        mpu.step()
        steps += 1
        if steps > 3_000_000:
            raise RuntimeError("did not finish")
    return lb, mem, writes


def main():
    build()
    lb, mem, writes = run()
    assert len(writes) == 200 * 161, len(writes)
    after = [(writes[161 * i + 160][0] - writes[161 * i + 159][0], writes[161 * i + 160][1]) for i in range(200)]
    assert set(after) == {(15, 0)}, set(after)
    w = [x for n, x in enumerate(writes) if n % 161 != 160]
    pic = gen_pattern.picture()
    for n, (c, v) in enumerate(w):
        line, px = divmod(n, 160)
        assert v == pic[line // 2][px], ("pixel", line, px, v, pic[line // 2][px])
    starts = [w[160 * i][0] for i in range(200)]
    gaps = sorted(set(b - a for a, b in zip(starts, starts[1:])))
    spaces = {}
    for i in range(200):
        for k in range(159):
            d = w[160 * i + k + 1][0] - w[160 * i + k][0]
            spaces.setdefault(k & 3, set()).add(d)
    print("pixels: all 32000 values are the pattern's")
    print("pixel spacing by position in the group of 4:", {k: sorted(v) for k, v in sorted(spaces.items())})
    print("line starts apart:", gaps, " mean %.3f" % ((starts[-1] - starts[0]) / 199))
    raster = (starts[0] // LINE + PHASE) % 312
    print("first pixel written in raster line", raster, "at cycle", starts[0] % LINE, "of it")
    assert gaps == [LINE], gaps
    assert raster == FIRST, raster
    assert spaces == {0: {16}, 1: {16}, 2: {16}, 3: {15}}, spaces
    print("OK")


if __name__ == "__main__":
    main()
