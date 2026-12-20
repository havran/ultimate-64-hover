"""py65 tests of victory.asm: its pictures against ref_victory.py, byte by byte, and the display's timing.

    python mega/test_victory.py             48 pictures, then the display in PAL and NTSC
    python mega/test_victory.py 300 301     these ticks only, and the cycles by routine
"""
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "tools", "py65"))

from py65.devices.mpu6502 import MPU  # noqa: E402
import gen_victory  # noqa: E402
import ref_victory as V  # noqa: E402

BUFS = (0x1000, 0x7000)


class Memory(list):
    """64 KB with the I/O at $d000-$dfff only while $01 shows it."""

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


def build(path):
    gen_victory.main()
    prg, lbl = os.path.join(path, "v.prg"), os.path.join(path, "v.lbl")
    subprocess.run([os.path.join(ROOT, "tools", "64tass", "64tass.exe"), "-a", "-q", "-D", "TEST=1",
                    os.path.join(HERE, "victory.asm"), "-o", prg, "-l", lbl], check=True)
    return prg, lbl


class Machine:
    def __init__(self, files):
        prg, lbl = files
        self.labels = {}
        for line in open(lbl):
            m = re.match(r"\s*([\w.]+)\s*=\s*(\$?)([0-9a-fA-F]+)\s*$", line)
            if m:
                self.labels[m.group(1)] = int(m.group(3), 16 if m.group(2) else 10)
        self.mpu = MPU()
        self.mem = self.mpu.memory = Memory()
        data = open(prg, "rb").read()
        self.mem[0x0801:0x0801 + len(data) - 2] = list(data[2:])
        self.mpu.pc = 0x080D
        self.run("main_loop")

    def run(self, label, prof=None):
        mpu, start = self.mpu, self.mpu.processorCycles
        stop = self.labels[label]
        while True:
            pc, at = mpu.pc, mpu.processorCycles
            mpu.step()
            if prof is not None:
                prof[pc] = prof.get(pc, 0) + mpu.processorCycles - at
            if mpu.pc == stop:
                return mpu.processorCycles - start
            assert mpu.processorCycles - start < 30_000_000, "%s not reached, pc %04x" % (label, mpu.pc)

    def picture(self, tick, prof=None):
        """Draws the picture of the tick: (its buffer, the cycles before and while it is drawn)."""
        l, mem = self.labels, self.mem
        mem[l["tick"]], mem[l["tick"] + 1] = tick & 255, tick >> 8
        mem[l["ready"]] = 0
        back = mem[l["back"]]
        self.run("main_loop") if self.mpu.pc != l["main_loop"] else None
        a = self.run("draw_start", prof)
        b = self.run("draw_done", prof)
        self.run("main_loop")
        return back, a, b

    def screen(self, back):
        mem = self.mem
        return [[v for b in range(V.COLS) for v in (lambda p: (p & 15, p >> 4))(
            list.__getitem__(mem, BUFS[back] + b * 128 + y))] for y in range(V.H)]


def compare(machine, tick, back):
    got, want = machine.screen(back), V.picture(*V.angles(tick), tick)
    if got == want:
        return
    bad = [(x, y) for y in range(V.H) for x in range(V.W) if got[y][x] != want[y][x]]
    out = os.path.join(tempfile.gettempdir(), "victory_bad.png")
    V.write_png(out, [got, want], 1)
    x, y = bad[0]
    raise AssertionError("tick %d: %d pixels differ, the first at %d, %d: %d, not %d (%s)" % (
        tick, len(bad), x, y, got[y][x], want[y][x], out))


def pictures(files, ticks):
    machine, out = Machine(files), []
    for t in ticks:
        back, a, b = machine.picture(t)
        compare(machine, t, back)
        out.append((t, a, b))
    return out


def display(files, ntsc):
    """The interrupt alone: three video frames; every pixel's value and the cycle it is written."""
    m = Machine(files)
    l, mem, mpu = m.labels, m.mem, m.mpu
    line, frame = (4095, 263) if ntsc else (3969, 312)
    top, row0, row1 = (47, 12, 116) if ntsc else (23, 0, 128)
    for tick in (500, 640):                             # both buffers full, the first one ready to be shown
        m.picture(tick)
    mem[l["ready"]], mem[l["shown"]] = 1, 1
    if ntsc:
        mpu.sp, mpu.pc = 0xF0, l["ntsc_on"]               # (its rts goes where the stack says)
        list.__setitem__(mem, 0x1F1, (l["main_loop"] - 1) & 255)
        list.__setitem__(mem, 0x1F2, (l["main_loop"] - 1) >> 8)
        m.run("main_loop")
        assert (mem[l["kfirst"]], mem[l["kend"]]) == (2 * row0, 2 * row1)
        mem[l["ktop"] + 1] = top - 5
    else:
        mem[l["kfirst"]] = mem[l["kend"]] = 0
    report = []
    for n, (jitter, tick) in enumerate(((0, 640), (1, 500), (5, 500))):
        mpu.processorCycles = ((top - 7) * line + 100 + jitter)
        mpu.sp = 0xF0
        for v in (0x12, 0x34, 0x20):
            list.__setitem__(mem, 0x100 + mpu.sp, v)
            mpu.sp -= 1
        list.__setitem__(mem, 1, 0x34)
        mpu.pc, start, writes = l["irq"], mpu.processorCycles, []
        while True:
            pc = mpu.pc
            op = list.__getitem__(mem, pc)
            if op in (0xCC, 0xAD, 0x8D, 0x8E):
                at = list.__getitem__(mem, pc + 1) | list.__getitem__(mem, pc + 2) << 8
                now = mpu.processorCycles + 3
                if at == 0xD012:
                    mem.io[0x12] = now // line % frame & 255
                elif at == 0xD011 and op == 0xAD:
                    mem.io[0x11] = 0x0B | (now // line % frame >= 256) << 7
                elif at == 0xD020:
                    writes.append((now, (mpu.a if op == 0x8D else mpu.x) & 15))
            mpu.step()
            if op == 0x40:
                break
        rows = 2 * (row1 - row0)
        assert len(writes) == rows * 385, "%d writes" % len(writes)
        want = V.picture(*V.angles(tick), tick)
        for r in range(rows):
            part = writes[r * 385:r * 385 + 385]
            first = part[0][0]
            assert first // line == top + r, "row %d is on line %d" % (r, first // line)
            assert first % line == writes[0][0] % line, "row %d starts at %d, not %d" % (
                r, first % line, writes[0][0] % line)
            for x in range(385):
                off = part[x][0] - first - 63 * (x // 8) - 8 * (x % 8)     # 8 pixels: 63 cycles
                assert -1 <= off <= 1, "pixel %d is off by %d" % (x, off)
            assert [v for _, v in part] == want[row0 + r // 2] + [0], "video frame %d, line %d" % (n, r)
        end = mpu.processorCycles
        report.append((writes[0][0] % line, end // line, (end - start) // line))
    print("%s: first pixel at cycle %s of its line, lines %d .. %d, the interrupt ends in line %d: %d lines free" % (
        "NTSC" if ntsc else "PAL", sorted({r[0] for r in report}), top, top + rows - 1, report[0][1],
        frame - (report[0][1] - (top - 7) + 1)), flush=True)


ROUTINES = ("angles", "matrix", "points", "facing", "sort", "smul", "umul", "draw_start", "chaina", "chainb", "clear",
            "span", "stars", "ship", "faces", "poly", "ewalk", "fill", "oldlo")


def main():
    with tempfile.TemporaryDirectory() as path:
        files = build(path)
        if len(sys.argv) > 1:
            m, prof = Machine(files), {}
            for t in map(int, sys.argv[1:]):
                back, a, b = m.picture(t, prof)
                print("tick %d: %d + %d cycles" % (t, a, b))
                compare(m, t, back)
            at = sorted((m.labels[r], r) for r in ROUTINES)
            for (lo, name), (hi, _) in zip(at, at[1:]):
                print("    %-10s %8d" % (name, sum(c for pc, c in prof.items() if lo <= pc < hi) // len(sys.argv[1:])))
            return
        ticks = list(range(0, 1440, 30))
        with ProcessPoolExecutor(8) as pool:
            jobs = [pool.submit(pictures, files, ticks[i::6]) for i in range(6)]
            shows = [pool.submit(display, files, n) for n in (False, True)]
            done = [r for j in jobs for r in j.result()]
            for s in shows:
                s.result()
        total = [a + b for _, a, b in done]
        print("%d pictures exact; cycles: mean %d, most %d; drawing mean %d" % (
            len(done), sum(total) // len(total), max(total), sum(b for _, _, b in done) // len(done)))


if __name__ == "__main__":
    main()
