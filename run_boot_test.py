"""py65 test of the start screen's report (boot.asm boot_report) against ref/lander_boot.py:
the text, the clock in MHz (24 by 16 bit division) and every decision, for hand picked and
random measurements. The timer measurement itself is not covered, it needs the machine.

    python run_boot_test.py
"""
import random
import re
import subprocess
import sys

import run_test as T
import gen_craft
import lander_boot as B

SCREEN = 0x0400


def build():
    gen_craft.main()
    prg, lbl = T.os.path.join(T.BUILD, "boot_test.prg"), T.os.path.join(T.BUILD, "boot_test.lbl")
    T.os.makedirs(T.BUILD, exist_ok=True)
    subprocess.run([T.ASM, "-a", "-q", "boot_test.asm", "-o", prg, "-l", lbl], cwd=T.ROOT, check=True)
    labels = {}
    for line in open(lbl):
        m = re.match(r"\s*(\w+)\s*=\s*(\$?)([0-9a-fA-F]+)\s*$", line)
        if m:
            labels[m.group(1)] = int(m.group(3), 16 if m.group(2) else 10)
    return prg, labels


def run(prg, labels, pal, tb, tt, rb, patches=()):
    m = T.Machine(prg, labels)
    for addr, value in patches:
        m.mem[addr] = value
    mem = m.mem
    mem[labels["b_pal"]] = pal
    mem[labels["b_tb"]], mem[labels["b_tb"] + 1] = tb & 255, tb >> 8
    mem[labels["b_tt"]], mem[labels["b_tt"] + 1] = tt & 255, tt >> 8
    mem[labels["b_rb"]] = rb
    m.mpu.pc = labels["entry"]
    m.run_to(labels["done"], limit=400000)
    return bytes(mem[SCREEN:SCREEN + 1000]), m.mpu.processorCycles


def cases():
    out = []
    base = (B.K[0] + 0) // 10, (B.K[1] + 0) // 10        # ticks of a 1 MHz clock, NTSC and PAL
    for pal in (0, 1):
        t1 = base[pal]
        out += [
            (pal, t1, t1, 0xFF),                              # stock C64 or emulator
            (pal, t1, t1, 0x8F),                              # registers answer, no speedup
            (pal, t1, t1 // 48, 0x8F),                        # the 48 MHz class
            (pal, t1, t1 // 64, 0x8F),                        # the 64 MHz class
            (pal, t1, t1 // 24, 0x8F),                        # a slow turbo
            (pal, t1 // 48, t1 // 48, 0xFF),                  # fast, fixed
            (pal, t1, 100, 0x8F), (pal, t1, 1, 0x8F),         # above 99.9: clamped
            (pal, 1, 1, 0xFF),
        ]
        for mhz in (150, 399, 400, 559, 560, 19, 20, 21):     # the decision boundaries
            for d in (-1, 0, 1):
                tick = max(1, B.K[pal] // mhz + d)
                out += [(pal, t1, tick, 0x8F), (pal, tick, tick, 0xFF), (pal, t1, tick, 0xFF)]
    rnd = random.Random(7)
    for _ in range(1500):
        pal = rnd.randrange(2)
        tb = rnd.choice([rnd.randrange(300, 65536), base[pal] + rnd.randrange(-300, 300)])
        tt = rnd.choice([rnd.randrange(300, 65536), tb // rnd.choice([1, 2, 3, 8, 16, 32, 48, 64]) + 1])
        out.append((pal, tb, tt, rnd.choice([0xFF, 0x8F, 0x0F, 0x00])))
    return out


def main():
    prg, labels = build()
    seen_machine, seen_turbo, warn, hint = set(), set(), set(), set()
    cycles = 0
    todo = cases()
    for n, (pal, tb, tt, rb) in enumerate(todo):
        got, c = run(prg, labels, pal, tb, tt, rb)
        want, d = B.screen(pal, tb, tt, rb)
        if got != want:
            bad = [i for i in range(1000) if got[i] != want[i]]
            raise AssertionError("case %d (pal %d ticks %d %d readback $%02x): %d bytes differ, first at row %d col %d "
                                 "(got $%02x, want $%02x)" % (n, pal, tb, tt, rb, len(bad), bad[0] // 40, bad[0] % 40,
                                                              got[bad[0]], want[bad[0]]))
        cycles = max(cycles, c)
        seen_machine.add(d["machine"])
        seen_turbo.add(d["turbo"])
        warn.add(d["warn"])
        hint.add(d["hint"])
    assert seen_machine == set(range(6)) and seen_turbo == set(range(4)) and warn == {True, False} and hint == {True, False}, \
        "not vacuous: machines %s turbo %s" % (seen_machine, seen_turbo)
    print("%d measurements exact: all 6 machines, all 4 turbo states, warning and hint on and off; report takes %d cycles (py65)"
          % (len(todo), cycles))
    print("self test: broken tables and thresholds, expect mismatches")
    wk = labels["b_working"]
    breaks = [("clock constant", [(labels["bk_mid"] + 1, T.Machine(prg, labels).mem[labels["bk_mid"] + 1] ^ 1)]),
              ("machine names", [(labels["bs_machlo"] + 4, T.Machine(prg, labels).mem[labels["bs_machlo"] + 5]),
                                 (labels["bs_machlo"] + 5, T.Machine(prg, labels).mem[labels["bs_machlo"] + 4])]),
              ("64 MHz threshold", [(wk + 9, 0x40)])]
    for name, patches in breaks:
        hit = None
        for pal, tb, tt, rb in cases():
            got, _ = run(prg, labels, pal, tb, tt, rb, patches)
            if got != B.screen(pal, tb, tt, rb)[0]:
                hit = (pal, tb, tt, rb)
                break
        assert hit, name + " not detected"
        print("    %s detected" % name)
    print("OK")


if __name__ == "__main__":
    main()
