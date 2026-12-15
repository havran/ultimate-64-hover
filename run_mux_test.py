"""py65 test of the sprite multiplexer scheduler (mux.asm: mx_commit) against ref/lander_mux.py.

    python run_mux_test.py

Entry lists (the craft with its exhaust, pool sprites, collisions, too low, too many) are put into
the vs_ arrays of the fly test build; the prime and the events that mx_commit builds are compared
with schedule(). The raster interrupt and the register writes are not in the TEST build: they are
checked in VICE (vice/run_lander_vice.py --mux) and on the Ultimate.
"""
import random
import sys

import run_test as T
import run_lander_test as LT
import lander_mux as MX

craft_entries = MX.craft_entries


def call(m, label):
    mem, mpu = m.mem, m.mpu
    mpu.sp = 0xFD
    mem[0x01FE], mem[0x01FF] = 0xFF, 0x03          # return to $0400
    mpu.pc = m.labels[label]
    start = mpu.processorCycles
    m.run_to(0x0400)
    return mpu.processorCycles - start


def run_case(m, entries):
    mem, lb = m.mem, m.labels
    call(m, "mx_clear")
    assert len(entries) <= MX.MAXENTRIES
    for i, e in enumerate(entries):
        mem[lb["vs_xlo"] + i] = e.x & 255
        mem[lb["vs_xhi"] + i] = e.x >> 8
        mem[lb["vs_y"] + i] = e.y
        mem[lb["vs_ptr"] + i] = e.ptr
        mem[lb["vs_col"] + i] = e.col
        mem[lb["vs_hw"] + i] = 255 if e.hw is None else e.hw
    mem[lb["vs_n"]] = len(entries)
    cycles = call(m, "mx_commit")
    prime, events, shown = MX.schedule(entries)
    enable, msb = MX.registers(prime)
    got_prime = {}
    for hw in range(8):
        if mem[lb["pr_used"] + hw]:
            got_prime[hw] = (mem[lb["pr_x"] + hw], mem[lb["pr_y"] + hw], mem[lb["pr_ptr"] + hw],
                             mem[lb["pr_col"] + hw])
    want_prime = {hw: (x & 255, y, p, c) for hw, (x, y, p, c) in prime.items()}
    assert got_prime == want_prime, ("prime", got_prime, want_prime, entries)
    assert (mem[lb["mx_enable"]], mem[lb["mx_msb"]]) == (enable, msb), ("registers", entries)
    nev = mem[lb["mx_nev"]]
    got_events = []
    for pos in range(nev):
        e = mem[lb["ev_ord"] + pos]
        reg = mem[lb["ev_reg"] + e]
        hw = reg >> 1
        bit = 1 << hw
        assert mem[lb["ev_clr"] + e] == (~bit & 255) and mem[lb["ev_set"] + e] in (0, bit)
        x = mem[lb["ev_x"] + e] + (256 if mem[lb["ev_set"] + e] else 0)
        got_events.append((mem[lb["ev_line"] + e], hw, x, mem[lb["ev_y"] + e], mem[lb["ev_ptr"] + e],
                           mem[lb["ev_col"] + e]))
    assert got_events == [tuple(ev) for ev in events], ("events", got_events, events, entries)
    return cycles, len(shown), nev


def random_entries(rng):
    n = rng.randint(0, 16)
    out = []
    pinned = {}             # at most two pinned pictures on a hardware sprite, GAP lines apart (the craft)
    for _ in range(n):
        hw = None if rng.random() < 0.7 else rng.randint(0, 7)
        y = rng.choice((rng.randint(30, 250), rng.randint(30, 80), rng.randint(0, 255)))
        if hw is not None:
            ys = pinned.setdefault(hw, [])
            if len(ys) == 2 or any(abs(y - o) < MX.HEIGHT + MX.GAP for o in ys):
                hw = None
            else:
                ys.append(y)
        out.append(MX.Entry(rng.randint(0, 343), y, rng.randint(0, 255), rng.randint(0, 15), hw))
    return out


def scenes():
    cases = []
    for spry in (30, 80, 119, 150, 200, 214, 216):
        cases.append(craft_entries(spry))
    # the craft and a few bullets above, among and below it
    for ys in ((40, 60, 90), (100, 105, 110, 115, 120), (150, 170, 190, 200, 210), (60, 61, 62, 63, 64, 65, 66, 67)):
        cases.append(craft_entries(100) + [MX.Entry(150 + 7 * i, y, 30 + i, 2 + i) for i, y in enumerate(ys)])
    for spry in (60, 100, 140):         # a sprite every 5 lines through and around the craft: it must find the free ones
        cases.append(craft_entries(spry) + [MX.Entry(40 + 3 * i, spry - 40 + 5 * i, 24 + i % 5, 2) for i in range(22)])
    cases.append([MX.Entry(10 * i, 100 + i, 24, 3) for i in range(16)])          # a crowd: most are dropped
    cases.append([MX.Entry(10, 100, 24, 3, hw=hw) for hw in range(8)]
                 + [MX.Entry(20, 90 + 4 * i, 25, 4) for i in range(8)])      # all pinned, the pool must dodge
    cases.append([MX.Entry(300, 100, 24, 3), MX.Entry(340, 140, 25, 4)])         # ninth bit of x
    cases.append([MX.Entry(0, 251, 24, 3), MX.Entry(0, 255, 24, 3)])             # too low
    cases.append([])
    rng = random.Random(64)
    cases += [random_entries(rng) for _ in range(300)]
    return cases


MUTATIONS = (               # label, offset, old, new: the test must see each of these
    ("gap between pictures", "mp_lp", 5, 3, 2),
    ("event line", "mc_event", 16, 1, 2),
    ("stable sort", "si_sh", 13, 0xF0, 0xEA),
    ("pool order", "mc_pool", 1, 7, 6),
    ("second pinned picture", "mc_pn2", 0, 0x9D, 0xBD),
)


def selftest():
    print("self test: break the scheduler, expect mismatches")
    cases = scenes()
    for what, label, offset, old, new in MUTATIONS:
        m = LT.load("fly_test")
        a = m.labels[label] + offset
        assert m.mem[a] == old, (what, m.mem[a])
        m.mem[a] = new
        try:
            for entries in cases:
                run_case(m, entries)
        except AssertionError:
            print("    %s detected" % what)
        else:
            raise SystemExit("self test: the broken scheduler (%s) passed" % what)


def main():
    m = LT.build("fly_test", 12, 12, **{"CELLS": 1, "JOY": 1, "CRAFT": 1, "FLY": 1}) \
        if len(sys.argv) > 1 and sys.argv[1] == "--build" else LT.load("fly_test")
    cases = scenes()
    worst = 0
    shown = events = 0
    for entries in cases:
        c, s, e = run_case(m, entries)
        worst = max(worst, c)
        shown += s
        events += e
    print("mx_commit matches the reference in %d cases (%d sprites shown, %d events); worst %d cycles "
          "(py65, 1 MHz), the craft alone %d" % (len(cases), shown, events, worst,
                                                 run_case(m, craft_entries(100))[0]))
    selftest()
    print("OK")


if __name__ == "__main__":
    main()
