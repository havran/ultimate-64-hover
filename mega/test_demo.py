"""The whole demo tape on the 6502 code: every picture's state against the reference, in pieces side by side.
Every piece starts from the reference's state at its first tick, so together they cover the tape.

    python mega/test_demo.py [pieces]           default: 9
"""
import os
import sys
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import demo_pilot as D  # noqa: E402
import test_land as T  # noqa: E402

G = T.G


def advance(state, joys):
    snd = state["snd"]
    for joy in joys:
        state = G.tick(state, joy)
    height = (state["alt"] >> 8) - (G.F.floor_height(state) + G.F.GEAR)
    return dict(state, snd=G.SD.sound(snd, state, height))


def piece(built, state, sticks, first):
    T.assemble = lambda *a, **k: built                  # (assembled once, by main)
    machine = T.build()
    labels, mem = machine.labels, machine.mem
    tape = D.encode(sticks)
    mem.reu[2 << 16:(2 << 16) + len(tape) + 2] = tape + bytes(2)
    if first:
        T.put(machine, state)
        mem[labels["m_dirty"]] = 1
    mem[labels["demo"]] = 1
    for at in range(0, len(sticks), G.TICKS):
        mem[labels["joyinj"]] = 0xFF
        state = advance(state, sticks[at:at + G.TICKS])
        machine.run_to(labels["phase2"], 5_000_000)
        machine.run_to(labels["frame_done"], 5_000_000)
        T.check_state(machine, state, "tick %d" % (first + at + G.TICKS))
    return len(sticks) // G.TICKS


def main():
    pieces = int(sys.argv[1]) if len(sys.argv) > 1 else 9
    sticks = D.decode(open(os.path.join(HERE, "demo.tape"), "rb").read())
    sticks = sticks[:len(sticks) // G.TICKS * G.TICKS]
    size = -(-len(sticks) // (pieces * G.TICKS)) * G.TICKS
    built = T.assemble("demo_test", TEST=1)
    state, jobs = G.start(), []
    with ProcessPoolExecutor(pieces) as pool:
        for first in range(0, len(sticks), size):
            part = sticks[first:first + size]
            jobs.append(pool.submit(piece, built, state, part, first))
            for at in range(0, len(part), G.TICKS):
                state = advance(state, part[at:at + G.TICKS])
        total = sum(j.result() for j in jobs)
    assert state["mode"] == G.F.LANDED and bin(state["visited"]).count("1") == 1 + D.PADS and state["lives"] == 3, state
    print("the demo: %d pictures (%.0f s), states exact; %d pads, score %d" % (total, len(sticks) / 50, D.PADS, state["score"]))


if __name__ == "__main__":
    main()
