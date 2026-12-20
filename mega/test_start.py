"""The start screen (start.asm) in py65 with a model of what it asks: the raster, CIA 2's timer, the
CPU's speed, the REU and the command interface.

    python mega/test_start.py            the cases, with the screens printed
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import test_land as T  # noqa: E402

SPACE = (7, 4)


class Machine(T.Banked):
    def __init__(self, lines=312, cycles=63, speed=63, reu=True, model="Ultimate 64-II", after=1_000_000):
        super().__init__()
        self.lines, self.cycles, self.speed = lines, cycles, speed
        self.has_reu, self.model = reu, model
        self.mpu = None
        # the Ultimate holds 1 MHz for `after` cycles of the 1 MHz clock after a program starts
        self.after, self.clock, self.counted = after, 0.0, 0
        self.latch, self.started, self.value = 0xFFFF, None, 0xFFFF
        self.command, self.reply = [], []

    def now(self):
        """Cycles of the 1 MHz clock gone."""
        gone, self.counted = self.mpu.processorCycles - self.counted, self.mpu.processorCycles
        slow = min(gone, max(0, self.after - self.clock))
        self.clock += slow + (gone - slow) / self.speed
        return int(self.clock)

    def timer(self):
        if self.started is None:
            return self.value
        gone = self.now() - self.started
        if gone > self.latch:                                # one shot: stops and reloads
            self.started, self.value = None, self.latch
            return self.value
        return self.latch - gone

    def __getitem__(self, a):
        if not self._io(a):
            return list.__getitem__(self, a)
        line = self.now() // self.cycles % self.lines
        if a == 0xD011:
            return 0x1B & 0x7F | (line >> 8) << 7
        if a == 0xD012:
            return line & 255
        if a in (0xDD04, 0xDD05):
            return self.timer() >> (8 * (a - 0xDD04)) & 255
        if a == 0xDD0E:
            self.timer()
            return 0x09 if self.started is not None else 0x08
        if 0xDF1C <= a <= 0xDF1F:
            if self.model is None:
                return 0xFF
            if a == 0xDF1C:
                return 0xA0 if self.reply else 0x20 if self.command == "pushed" else 0
            if a == 0xDF1D:
                return 0xC9
            if a == 0xDF1E:
                return self.reply.pop(0) if self.reply else 0
            return 0
        return super().__getitem__(a)

    def __setitem__(self, a, v):
        if not self._io(a):
            return list.__setitem__(self, a, v)
        if a == 0xDD0E:
            if v & 1:
                self.latch = self.io[0xD04] | self.io[0xD05] << 8
                self.started = self.now()
            else:
                self.value, self.started = self.timer(), None
        if a in (0xDF01,) and not self.has_reu:
            return
        if self.model is not None and a == 0xDF1D:
            self.command.append(v)
            return
        if self.model is not None and a == 0xDF1C:
            if v & 1:
                assert self.command == [4, 0x28, 0], self.command
                self.command, self.reply = "pushed", list(self.model.encode())
            elif v & 2:
                self.command, self.reply = [], []
            return
        super().__setitem__(a, v)


def text(mem, row):
    def char(c):
        if 1 <= c <= 26:
            return chr(ord("a") + c - 1)
        return "-" if c == 0x40 else chr(c)
    return "".join(char(mem[0x400 + 40 * row + i]) for i in range(40)).rstrip()


def run(name, go=False, fire=False, pace=2, late=False, **hardware):
    """Run check_machine up to its screen, then press SPACE (go: poke st_go instead, fire: the
    joystick's button). pace: video
    frames before each line of the check list (the program's: 50, slow to simulate at 64 MHz).
    The lines' times come back in `seen`. late: wait for the turbo to show up on the finished screen."""
    prg, labels = T.assemble("land")
    mem = Machine(**hardware)
    mpu = T.T.MPU(memory=mem)
    mem.mpu = mpu
    data = open(prg, "rb").read()
    load = data[0] | data[1] << 8
    list.__setitem__(mem, slice(load, load + len(data) - 2), list(data[2:]))
    list.__setitem__(mem, 1, 0x35)
    if pace != 50:
        assert mem[labels["st_pace"] + 1] == 50
        mem[labels["st_pace"] + 1] = pace
    if hardware.get("speed", 63) > 1:                    # short video frames: py65 is slow
        at = labels["st_frame"]
        assert (mem[at + 1], mem[at + 3]) == (20000 & 255, 20000 >> 8)
        mem[at + 1], mem[at + 3] = 200, 0
    mpu.pc, mpu.sp = labels["check_machine"], 0xFD
    mem[0x1FE], mem[0x1FF] = 0xFF, 0xFF                  # rts goes to $0000

    def until(*targets):
        for _ in range(20_000_000):
            mpu.step()
            if mpu.pc in targets:
                return mpu.pc
        raise AssertionError("%s: stuck at $%04x" % (name, mpu.pc))

    seen.clear()                                          # label -> (second, the screen then)
    while until(labels["st_unpressed"], labels["st_item"], labels["st_turbowait"]) != labels["st_unpressed"]:
        where = "item%d" % mpu.x if mpu.pc == labels["st_item"] else "turbowait"
        seen.setdefault(where, (mem.now() / 1e6, [text(mem, row) for row in range(25)]))
        mpu.step()
    screen = [text(mem, row) for row in range(25)]
    print("--- %s (ntsc %d)" % (name, mem[labels["ntsc"]]))
    print("\n".join(line for line in screen if line))
    until(labels["st_space"])                             # waiting for SPACE to be up
    for _ in range(2):
        until(labels["st_space"])
    for _ in range(3):                                    # nothing pressed: it stays
        assert until(labels["st_space"], labels["st_again"], 0) == labels["st_space"]
    for _ in range(100 if late else 0):                   # it keeps measuring and draws again
        until(labels["st_space"])
        seen["late"] = [text(mem, row) for row in range(25)]
        if "Enabled (64 MHz)" in "".join(seen["late"]):
            break
    if go:
        mem[labels["st_go"]] = 1
    elif fire:
        mem.stick = 0xEF
    else:
        mem.keys = {SPACE}
    for n in range(2000):
        where = until(labels["st_space"], labels["st_again"], 0)
        if where != labels["st_space"]:
            assert go or n > 2, "%s: it goes on before the button is up" % name
            break
        if n == 2:
            mem.keys, mem.stick = set(), 0xFF            # up again
    assert where != labels["st_space"], "%s: SPACE does nothing" % name
    return screen, mem[labels["ntsc"]], where == 0        # True: the game starts


seen = {}


def expect(screen, *parts):
    whole = "\n".join(screen)
    for part in parts:
        assert part in whole, "%r is not on the screen" % part


def main():
    screen, ntsc, starts = run("PAL, all there")
    expect(screen, "VIDEO MODE: PAL", "SYSTEM:     Ultimate 64-II",
           "TURBO:      Enabled (64 MHz)", "REU:        Enabled", "SPACE or fire to play, F1: demo", "RETURN")
    assert ntsc == 0 and starts
    screen, ntsc, starts = run("NTSC, all there", lines=263, cycles=65)
    expect(screen, "VIDEO MODE: NTSC", "Enabled (64 MHz)", "SPACE or fire to play, F1: demo")
    assert ntsc == 1 and starts
    screen, ntsc, starts = run("turbo off", speed=1, pace=50)          # at the program's own pace
    expect(screen, "VIDEO MODE: PAL", "NOT ENABLED", "Turbo Control: U64 Turbo Registers", "check again")
    assert not starts
    times = [seen["item%d" % n][0] for n in range(1, 5)]
    print("    the lines came at %s s" % ", ".join("%.1f" % t for t in times))
    assert all(0.9 < b - a for a, b in zip(times, times[1:])), times
    assert "TURBO:" not in "".join(seen["item2"][1]) and "waiting..." in "".join(seen["turbowait"][1])
    assert "REU:" not in "".join(seen["turbowait"][1]) and "Please wait..." in "".join(seen["turbowait"][1])
    screen, ntsc, starts = run("turbo 48 MHz", speed=47, model="Ultimate 64 Elite")
    expect(screen, "Enabled (48 MHz)", "64 MHz needed", "SYSTEM:     Ultimate 64 Elite", "check again")
    assert not starts
    screen, ntsc, starts = run("no REU, no command interface", reu=False, model=None)
    expect(screen, "REU:        NOT FOUND", "RAM Expansion Unit: Enabled", "SYSTEM:     unknown (no Cmd Interface)", "check again")
    assert not starts
    screen, ntsc, starts = run("neither PAL nor NTSC", cycles=65)
    expect(screen, "VIDEO MODE: not PAL or NTSC", "Set System Mode to PAL or NTSC.", "check again")
    assert not starts
    screen, ntsc, starts = run("nothing there", speed=1, reu=False, model=None, lines=263, cycles=63)
    expect(screen, "Set System Mode", "NOT ENABLED", "NOT FOUND")
    screen, ntsc, starts = run("turbo there at once", after=0)
    expect(screen, "Enabled (64 MHz)")
    screen, ntsc, starts = run("turbo later than the screen waits", after=2_500_000, late=True)
    expect(screen, "NOT ENABLED", "check again")
    expect(seen["late"], "Enabled (64 MHz)", "SPACE or fire to play, F1: demo")
    assert starts
    screen, ntsc, starts = run("go poked instead of SPACE", go=True)
    assert starts
    screen, ntsc, starts = run("fire instead of SPACE", fire=True)
    assert starts
    print("OK")


if __name__ == "__main__":
    main()
