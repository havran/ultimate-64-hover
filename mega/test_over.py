"""The end of a game in py65: won, the victory scene, the high scores, the start screen; lost, the high
scores; F3 on the start screen. On test_start.py's model of the machine (the raster, the timer, the REU).

    python mega/test_over.py
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import test_start as S  # noqa: E402

T = S.T
UP, DOWN, LEFT, RIGHT, FIRE = 1, 2, 4, 8, 16
LIST = 0x21F00                                  # the list in the REU


class Game:
    def __init__(self):
        prg, self.l = T.assemble("land")
        self.mem = mem = S.Machine(after=0)
        self.mpu = mem.mpu = T.T.MPU(memory=mem)
        data = open(prg, "rb").read()[2:]
        self.image = list(data)
        self.end = 0x801 + len(data)
        list.__setitem__(mem, slice(0x801, self.end), list(data))
        assert self.end == self.l["image_end"]
        self.mpu.pc = 0x080D
        self.until("start_warm")                # the image is in the REU
        assert mem.reu[0x22000:0x22000 + len(data)] == data, "the image in the REU"

    def until(self, *targets, limit=8_000_000):
        want = [self.l.get(t, t) for t in targets]
        for _ in range(limit):
            self.mpu.step()
            if self.mpu.pc in want:
                return targets[want.index(self.mpu.pc)]
        raise AssertionError("stuck at $%04x, waiting for %s" % (self.mpu.pc, targets))

    def over(self, how, score):
        """The game's code calls game_over; back at start_warm."""
        mem, l = self.mem, self.l
        mem[l["m_score"]], mem[l["m_score"] + 1] = score & 255, score >> 8
        for a in range(0x4C00, 0xD000):         # the picture is where the rest of the program was
            list.__setitem__(mem, a, 0x55)
        self.mpu.pc, self.mpu.a = l["game_over"], how
        self.until("start_warm")
        self.check_image()

    def check_image(self):
        got = [list.__getitem__(self.mem, a) for a in range(0x801, self.end)]
        assert got == self.image, "the image did not come back"
        at = self.l["st_frame"]                 # short video frames: py65 is slow
        self.mem[at + 1], self.mem[at + 3] = 200, 0

    def rows(self):
        return [S.text(self.mem, r) for r in range(25)]

    def list(self):
        """[(name, points)] on the screen."""
        out = []
        for r in range(5, 21, 2):
            row = "".join(chr(self.mem[0x400 + 40 * r + i] & 0x7F) for i in range(40))
            out.append((row[15:18], int(row[23:28])))
        return out

    def stored(self):
        e = self.mem.reu[LIST:LIST + 41]
        return [(bytes(e[1 + 8 * k + i] for k in range(3)).decode(), e[25 + i] | e[33 + i] << 8) for i in range(8)]

    def enter(self, *moves):
        """Each move: a stick's bits or a key; held for a frame, then let go for one."""
        mem = self.mem
        for m in moves:
            if isinstance(m, tuple):
                mem.keys = {m}
            else:
                mem.stick = 0xFF & ~m
            for _ in range(2):
                if self.until("hs_enter", "hs_stay", "st_unpressed") == "hs_stay":
                    break
            mem.keys, mem.stick = set(), 0xFF
            for _ in range(2):
                if self.mpu.pc == self.l["hs_stay"] or self.until("hs_enter", "hs_stay") == "hs_stay":
                    return

    def press(self, *targets):
        """Fire, and up again."""
        for _ in range(4):
            self.until("st_space")
        self.mem.stick = 0xEF
        for _ in range(3):
            self.until("st_space")
        self.mem.stick = 0xFF
        return self.until(*targets)


DEFAULT = [("ACE", 3000), ("SKY", 2500), ("JET", 2000), ("ORB", 1500), ("FLY", 1000), ("PAD", 600), ("C64", 300),
           ("TRY", 100)]


def won(game):
    mem, l = game.mem, game.l
    game.over(2, 2100)
    assert mem[l["warm"] if "warm" in l else l["WARM"]] == 2
    game.until(0x080D)
    scene = open(os.path.join(HERE, "victory_game.prg"), "rb").read()[2:]
    at = game.mpu.processorCycles
    got = bytes(list.__getitem__(mem, a) for a in range(0x801, 0x801 + len(scene)))
    assert got == scene, "the scene is not what was assembled"
    labels = scene_labels()
    main, leave = labels["main_loop"], 0x0100
    mem.stick = 0xEF                            # the button still down from the flight: it stays
    game.until(main, limit=8_000_000)
    start = game.mpu.processorCycles - at
    assert mem[labels["kfirst"]] == mem[labels["kend"]] == 0, "the scene takes PAL for NTSC"
    video(game, labels)
    game.until(labels["draw_start"])
    mem.stick = 0xFF
    mem[labels["ready"]] = 0
    for _ in range(2):                          # (no interrupt here: nobody shows the pictures)
        game.until(main)
        mem[labels["ready"]] = 0
        game.until(labels["draw_start"])
    mem.stick = 0xEF
    game.until(leave)
    assert not mem.io[0x1A], "the scene leaves its interrupt on"
    assert mem[1] == 0x35 and game.mpu.p & 4
    game.until("start_warm")
    game.check_image()
    print("won: the scene starts (%d cycles from its entry to the first picture) and fire leaves it" % start)
    game.until("st_unpressed")
    mem.stick = 0xFF
    game.until("hs_enter")
    assert game.list() == [("ACE", 3000), ("SKY", 2500), ("AAA", 2100), ("JET", 2000), ("ORB", 1500), ("FLY", 1000),
                           ("PAD", 600), ("C64", 300)], game.list()
    assert "02100" in game.rows()[22] and "three letters" in game.rows()[24], game.rows()
    mem.stick = 0xFF
    game.until("hs_enter")
    # B by the stick, right; down: the dot, left, right, right; J by its key: done
    game.enter(UP, RIGHT, DOWN, LEFT, RIGHT, RIGHT, (4, 2))
    want = [("ACE", 3000), ("SKY", 2500), ("B.J", 2100), ("JET", 2000), ("ORB", 1500), ("FLY", 1000), ("PAD", 600),
            ("C64", 300)]
    assert game.stored() == want, game.stored()
    game.until("st_space")
    assert game.list() == want, game.list()
    print("\n".join(r for r in game.rows() if r))
    assert game.rows()[24].strip() == "SPACE or fire", game.rows()[24]
    game.press("check_machine")
    print("won: the name entered, the list in the REU, then the start screen")
    start_screen(game, want)


def start_screen(game, want):
    """F3 shows the list, fire goes back; then the game starts."""
    mem, l = game.mem, game.l
    mem[l["st_pace"] + 1] = 2
    game.until("st_wait")
    assert "SPACE or fire to play" in "".join(game.rows()) and "F3: scores" in "".join(game.rows())
    mem.keys = {(0, 5)}
    game.until("hiscore")
    mem.keys = set()
    game.until("hs_stay")
    assert game.list() == want, game.list()
    game.press("st_again")
    game.until("st_wait")
    assert "SPACE or fire to play" in "".join(game.rows())
    mem.keys = {S.SPACE}
    game.until("st_done")
    mem.keys = set()
    game.until("main_loop")
    assert mem[l["m_lives"]] == 3 and mem[l["ex_t"]] == 0 and mem[l["demo"]] == 0
    world = [h for row in T.G.WD.COARSE for h in row]
    assert [v & 0x7F for v in mem.reu[0:128]] == [v & 0x7F for v in world[0:128]], "the world in the REU"
    print("the start screen: F3 the list, back, SPACE the game")


def lost(game):
    mem = game.mem
    game.over(3, 99)                            # too few points: only the list
    game.until("hs_stay")
    assert game.list() == DEFAULT and "00099" in game.rows()[22], (game.list(), game.rows())
    game.press("check_machine")
    game.until("st_wait")
    # the next game: the last place; the cursor keys held repeat slowly; the program loaded anew keeps the list
    game.over(3, 101)
    game.until("hs_enter")
    assert game.list()[7] == ("AAA", 101)
    game.enter((7, 6), (7, 0), (7, 3))          # Q, 1, 2 by the keys
    assert game.stored() == DEFAULT[:7] + [("Q12", 101)], game.stored()
    game.press("check_machine")
    mem.reu[LIST + 30] ^= 4                     # a bit broken: the list to begin with
    game.over(3, 0)
    game.until("hs_stay")
    assert game.list() == DEFAULT, (game.list(), game.rows()[22])
    print("lost: no place, the last place, a broken list")


def video(game, labels):
    """The scene's look at the raster, begun at every moment of the last line's end: always 311 or 262."""
    mem, mpu = game.mem, game.mpu
    keep = mpu.pc, mpu.sp, mem.clock, mem.lines, mem.cycles
    mem.now()
    for lines, cycles in ((312, 63), (263, 65)):
        mem.lines, mem.cycles = lines, cycles
        for phase in range(40):
            mem.clock = float((lines - 1) * cycles) + phase / mem.speed
            mem.counted = mpu.processorCycles
            mem[0x1F8], mem[0x1F9], mpu.sp, mpu.pc = 0xFF, 0x3F, 0xF7, labels["lastline"]
            game.until(0x4000)
            assert mem[labels["t"]] == (lines - 1) & 255, "line %d, not %d" % (mem[labels["t"]], lines - 1)
    mpu.pc, mpu.sp, mem.clock, mem.lines, mem.cycles = keep


def scene_labels():
    import re
    import subprocess
    import tempfile
    with tempfile.TemporaryDirectory() as d:
        lbl = os.path.join(d, "v.lbl")
        subprocess.run([T.T.ASM, "-a", "-q", "-D", "GAME=1", os.path.join(HERE, "victory.asm"), "-o",
                        os.path.join(d, "v.prg"), "-l", lbl], check=True)
        out = {}
        for line in open(lbl):
            m = re.match(r"\s*(\w+)\s*=\s*(\$?)([0-9a-fA-F]+)\s*$", line)
            if m:
                out[m.group(1)] = int(m.group(3), 16 if m.group(2) else 10)
    return out


if __name__ == "__main__":
    cases = {"won": won, "lost": lost}
    for name in sys.argv[1:] or cases:
        cases[name](Game())
    print("OK")
