"""py65 check of mega/land.asm against mega/ref_land.py.

    python mega\\test_land.py            all checks
    python mega\\test_land.py --quick

1. single pictures: random places, camera heights, headings and tilts, every byte of the picture
   and every pixel of the text around it, as the VIC would show the screen, the colour RAM and the
   characters; the tables that lie in the buffer's unshown rows stay as they were;
2. flights: the joystick (joyinj) over many pictures, the buffer after each, with the cycles of
   the two phases;
3. the whole program with a fake raster: every picture shown must be a complete one, the display
   must never fall into clearing and filling, and the VIC must get no chance of a bad line while the
   picture is written (it would stop the CPU and shift the rows).
The display itself is engine.asm, checked by test_wide.py. The height map lies under the I/O:
the harness banks $d000-$dfff by $01.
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
import gen_land  # noqa: E402
import ref_land as G  # noqa: E402

L, SH = G.L, G.SH
NTSC = "--ntsc" in sys.argv         # the machine in NTSC: lines of 65 cycles, 263 of them
LINE, TOPLINE = (65 if NTSC else 63) * 63, 62
FRAME = 263 if NTSC else 312        # raster lines of a video frame
FIRSTROW = G.GM.HUD_H               # the rows above are not shown: code and tables lie in their pages
LINES = G.H - FIRSTROW
IRQLINE = TOPLINE - 7
TEXT_ROWS_AT = (51,)                # the text row over the picture starts here (bad lines as usual)
TEXT_ABOVE_END = 52                 # from here to the first text row under the picture no bad line
TEXT_BELOW = 195                    # the two text rows under the picture start here: a line under it
# what one display leaves of a frame
FREE = LINE * (FRAME - (TOPLINE + LINES + 1 - IRQLINE))
FIRST_PIXEL = (TOPLINE, 1062)            # raster line and cycle of the picture's first write
# a bad line can begin anywhere in these cycles of a raster line (cycle 0 here is about the VIC's first)
BADLINE_FROM, BADLINE_TO = 600, 3600
UP, DOWN, LEFT, RIGHT, FIRE = 1, 2, 4, 8, 16
# the POT registers read 0 after port A has chosen other ports, until the SID has measured anew: up to 8 to
# 10 raster lines (measured, real Ultimate 64-II)
POT_SETTLE = 10 * 63 * 63


def assemble(name, **defines):
    gen_land.main()
    prg, lbl = os.path.join(HERE, name + ".prg"), os.path.join(HERE, name + ".lbl")
    cmd = [T.ASM, "-a", "-q", os.path.join(HERE, "land.asm"), "-o", prg, "-l", lbl]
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


class Banked(list):
    """64 KB with the I/O at $d000-$dfff only while $01 shows it, RAM under it otherwise."""

    def __init__(self):
        super().__init__([0] * 0x10000)
        self.io = [0] * 0x1000
        self.reu = bytearray(0x30000)       # 192 KB: bank 2 holds the demo's tape
        self.moved = 0                      # bytes the DMA has carried
        self.stick = 0xFF                   # joystick 2: a 0 bit pulls its line of port A low
        self.keys = set()                   # keys down: (column, row) of the matrix
        self.pots = {1: (255, 255), 2: (255, 255)}      # POT X, POT Y of the two ports
        self.mpu, self.switched = None, None            # the cycle port A last chose other ports for them
        list.__setitem__(self, 1, 0x37)

    def _io(self, a):
        bank = list.__getitem__(self, 1)
        return isinstance(a, int) and 0xD000 <= a < 0xE000 and bank & 3 and bank & 4

    def __getitem__(self, a):
        if not self._io(a):
            return list.__getitem__(self, a)
        if a == 0xDC00:
            return self.io[0xC00] & self.stick
        if a == 0xDC01:                     # the rows of the keys down in the columns pulled low
            low = ~(self.io[0xC00] & self.stick)
            return 0xFF & ~sum(1 << row for row in {r for c, r in self.keys if low >> c & 1})
        if a in (0xD419, 0xD41A):           # the ports connected by bit 6 (1) and bit 7 (2); none: open
            if self.switched is not None and 0 <= self.mpu.processorCycles - self.switched < POT_SETTLE:
                return 0
            rest = self.io[0xC00]
            return min([self.pots[p][a - 0xD419] for p in (1, 2) if rest >> 5 + p & 1] or [255])
        return self.io[a - 0xD000]

    def __setitem__(self, a, v):
        if self._io(a):
            if a == 0xDC00 and (v ^ self.io[0xC00]) & 0xC0 and self.mpu:
                self.switched = self.mpu.processorCycles
            self.io[a - 0xD000] = v
            if a == 0xDF01 and v & 0x80:
                self._dma(v)
        else:
            list.__setitem__(self, a, v)

    def _dma(self, command):
        """The REU: C64 -> REU or back, started at once (the only way world.asm uses it)."""
        assert command & 0x10 and command & 3 in (0, 1), "a DMA command the harness does not know: %02x" % command
        r = self.io[0xF02:0xF09]
        c64, at, n = r[0] | r[1] << 8, r[2] | r[3] << 8 | r[4] << 16, r[5] | r[6] << 8
        assert n and at + n <= len(self.reu), (at, n)
        for i in range(n):
            if command & 1:
                self[c64 + i] = self.reu[at + i]
            else:
                self.reu[at + i] = self[c64 + i]
        self.moved += n
        # without autoload the registers stay behind the end, the length at 1
        c64, at = c64 + n, at + n
        self.io[0xF02:0xF09] = [c64 & 255, c64 >> 8 & 255, at & 255, at >> 8 & 255, at >> 16, 1, 0]


def machine_of(prg, labels):
    """run_test.Machine with the banking."""
    machine = T.Machine.__new__(T.Machine)
    machine.labels, machine.mpu, machine.cycles_by_pc = labels, T.MPU(memory=Banked()), None
    machine.mem = machine.mpu.memory
    machine.mem.mpu = machine.mpu
    with open(prg, "rb") as f:
        data = f.read()
    load = data[0] | data[1] << 8
    machine.mem[load:load + len(data) - 2] = list(data[2:])
    machine.image = (load, data[2:])
    machine.mpu.pc = 0x080D
    return machine


def build():
    machine = machine_of(*assemble("land_test", TEST=1))
    machine.run_to(machine.labels["main_loop"], 100_000_000)      # the world into the REU takes a while
    # the characters and the tables behind them (up to the sound's code, which keeps variables)
    low, high = 0x4000 - 8 * machine.labels["HUD_CHARS"], machine.labels["snd_tune"]
    machine.constant = (low, high, machine.mem[low:high])
    return machine


def buffer(machine):
    base = machine.labels["BUF"]
    return [bytes(machine.mem[(base + y) << 8:((base + y) << 8) + G.W // 2]) for y in range(G.H)]


def compare(got, want, what):
    for y in range(FIRSTROW, G.H):
        if got[y] != want[y]:
            bad = [k for k in range(G.W // 2) if got[y][k] != want[y][k]]
            raise AssertionError("%s: row %d differs in %d bytes from %d, got %s want %s"
                                 % (what, y, len(bad), bad[0], [hex(got[y][k]) for k in bad[:8]],
                                    [hex(want[y][k]) for k in bad[:8]]))


def expected(state, stats=None):
    return G.H_buffer(G.picture(state, stats=stats))


def check_text(machine, state, what):
    """The text rows as the VIC shows them: the screen at $0400, the colour RAM, the characters."""
    mem, io = machine.mem, machine.mem.io
    assert (io[0x16] & 0x1F, io[0x18] & 0xFE, io[0x22] & 15) == (0x18, 0x1E, G.GM.DGREY), \
        "%s: the VIC is not set for the text (multicolour, $d022)" % what
    cells = []
    for i in range(G.GM.TEXT_W * G.GM.TEXT_ROWS):
        at = 0x3800 + 8 * mem[0x400 + i]
        cells.append((tuple(mem[at:at + 8]), io[0x800 + i] & 15))
    got, want = G.GM.cells_image(cells), G.hud_image(state)
    bad = [(y, x) for y in range(len(want)) for x in range(len(want[0])) if got[y][x] != want[y][x]]
    assert not bad, "%s: the text differs in %d pixels, first at %s: got %d want %d" \
        % (what, len(bad), bad[0], got[bad[0][0]][bad[0][1]], want[bad[0][0]][bad[0][1]])
    assert mem[0x3FFF] == 0, "%s: the VIC's idle byte" % what
    constant = machine.constant
    assert mem[constant[0]:constant[1]] == constant[2], "%s: a table in the buffer's top rows changed" % what


FIELDS = (("camx", 2), ("camz", 2), ("f_xh", 1), ("f_zh", 1), ("f_pad", 1), ("m_visited", 2), ("m_target", 1), ("m_lives", 1), ("m_score", 2), ("m_bonus", 1), ("m_sub", 1), ("m_win", 1), ("snd_mode", 1), ("snd_vis", 2), ("snd_at", 1), ("snd_left", 1), ("snd_ctrl", 1), ("snd_beep", 1), ("f_xfrac", 1), ("f_zfrac", 1), ("f_alt", 2), ("f_vx", 2), ("f_vz", 2),
          ("f_vy", 2), ("c_yaw", 1), ("c_tilt", 1), ("f_mode", 1), ("f_timer", 1), ("f_fuel", 2),
          ("sh_cool", 1), ("spin", 1), ("spinh", 1), ("ex_t", 1), ("ex_bx", 1), ("ex_bz", 1))
# a shot's arrays: (name, which of its values, the byte)
SHOT_BYTES = (("sh_xl", 0, 0), ("sh_xh", 0, 8), ("sh_zl", 1, 0), ("sh_zh", 1, 8), ("sh_al", 2, 0),
              ("sh_ah", 2, 8), ("sh_vx", 3, 0), ("sh_vz", 4, 0), ("sh_vyl", 5, 0), ("sh_vyh", 5, 8),
              ("sh_life", 6, 0))
MODES = {G.F.FLYING: "flying", G.F.LANDED: "landed", G.F.CRASHED: "crashed"}


def fields(state):
    """A state as the bytes the program keeps (the timer counts only while crashed)."""
    return {"camx": state["x"] >> 8 & 0xFFFF, "camz": state["z"] >> 8 & 0xFFFF, "f_xh": state["x"] >> 24,
            "f_zh": state["z"] >> 24, "f_pad": state["pad"], "m_visited": state["visited"], "m_target": state["target"],
            "m_lives": state["lives"], "m_score": state["score"], "m_bonus": state["bonus"], "m_sub": state["sub"],
            "m_win": state["win"], "snd_mode": state["snd"]["mode"], "snd_vis": state["snd"]["visited"],
            "snd_at": state["snd"]["at"], "snd_left": state["snd"]["left"], "snd_ctrl": state["snd"]["ctrl"],
            "snd_beep": state["snd"]["beep"], "f_xfrac": state["x"] & 255,
            "f_zfrac": state["z"] & 255, "f_alt": state["alt"], "f_vx": state["vx"] & 0xFFFF,
            "f_vz": state["vz"] & 0xFFFF, "f_vy": state["vy"] & 0xFFFF, "c_yaw": state["yaw"],
            "c_tilt": state["tilt"], "f_mode": state["mode"], "f_timer": state["timer"], "f_fuel": state["fuel"],
            "sh_cool": state["cool"], "spin": state["spin"] & 255, "spinh": state["spin"] >> 8, "ex_t": state["boom"][0], "ex_bx": state["boom"][1],
            "ex_bz": state["boom"][2]}


def put_shots(machine, state):
    for i, shot in enumerate(state["shots"]):
        for name, k, shift in SHOT_BYTES:
            machine.mem[machine.labels[name] + i] = shot[k] >> shift & 255


def check_shots(machine, state, what):
    for i, shot in enumerate(state["shots"]):
        got = [machine.mem[machine.labels[name] + i] for name, _, _ in SHOT_BYTES]
        want = [shot[k] >> shift & 255 for _, k, shift in SHOT_BYTES]
        assert got[-1] == want[-1] and (not want[-1] or got == want), "%s: shot %d is %s, not %s" % (what, i, got, want)


def put(machine, state):
    put_plume(machine, state)
    put_shots(machine, state)
    put_sd(machine, state)
    machine.mem.io[0x400:0x419] = list(state["snd"]["sid"])
    want = fields(state)
    for name, size in FIELDS:
        for k in range(size):
            machine.mem[machine.labels[name] + k] = want[name] >> 8 * k & 255


def put_plume(machine, state):
    """The particles (under the I/O) and their random number."""
    mem, labels = machine.mem, machine.labels
    for i, p in enumerate(state["plume"]):
        for name, v in zip(("pl_x", "pl_y", "pl_vx", "pl_vy", "pl_age"), p):
            list.__setitem__(mem, labels[name] + i, v & 255)
    mem[labels["pl_rng"]] = state["rng"]


def check_plume(machine, state, what):
    mem, labels = machine.mem, machine.labels
    for i, p in enumerate(state["plume"]):
        got = [list.__getitem__(mem, labels[name] + i) for name in ("pl_x", "pl_y", "pl_vx", "pl_vy", "pl_age")]
        assert got[4] == p[4] and (not p[4] or got == [v & 255 for v in p]), \
            "%s: particle %d is %s, not %s" % (what, i, got, p)
    assert mem[labels["pl_rng"]] == state["rng"], "%s: the random number" % what


def put_sd(machine, state):
    for i, (a, b) in enumerate(state["sd"]):
        machine.mem[machine.labels["sd_a"] + i], machine.mem[machine.labels["sd_b"] + i] = a, b


def check_sd(machine, state, what):
    got = tuple((machine.mem[machine.labels["sd_a"] + i], machine.mem[machine.labels["sd_b"] + i]) for i in range(8))
    assert got == state["sd"], "%s: the saucers hit %s, want %s" % (what, got, state["sd"])


def check_state(machine, state, what):
    check_plume(machine, state, what)
    check_shots(machine, state, what)
    check_sd(machine, state, what)
    sid = tuple(machine.mem.io[0x400:0x419])
    assert sid == state["snd"]["sid"], "%s: the SID's registers %s, want %s" % (what, sid, state["snd"]["sid"])
    want = fields(state)
    for name, size in FIELDS:
        got = sum(machine.mem[machine.labels[name] + k] << 8 * k for k in range(size))
        if name == "f_timer" and state["mode"] != G.F.CRASHED:
            continue
        if name in ("ex_bx", "ex_bz") and not state["boom"][0]:     # (a burst over keeps its place)
            continue
        assert got == want[name], "%s: %s is %d, want %d" % (what, name, got, want[name])


def near_object(rnd):
    """A state with the craft over or beside an object, about as high as it."""
    while True:
        x, z = rnd.randrange(G.WD.N), rnd.randrange(G.WD.N)
        kind = G.OBJ.at(x, z, G.L.HMAP[z][x])
        if kind:
            break
    posx, posz = rnd.randrange(32), rnd.randrange(32)
    camx, camz = (x * 32 + posx) * 8, (z * 32 + posz - G.F.SHIPREL) * 8
    tall = G.OBJ.SPEC[kind]["wall"] + G.OBJ.SPEC[kind]["roof"]
    alt = G.L.HMAP[z][x] + G.F.GEAR + rnd.randrange(-4, tall * 2)
    return {"x": camx << 8 & G.POS_MASK, "z": camz << 8 & G.POS_MASK, "alt": max(0, alt) * 256, "mode": G.F.FLYING}


SAUCER_VIEWS = None


def near_saucer(rnd):
    """A state with a saucer or more in sight: the craft at a random height about the saucers' (the
    camera may end up above or below one)."""
    global SAUCER_VIEWS
    if SAUCER_VIEWS is None:
        SAUCER_VIEWS = [(x, z, n) for z in range(0, G.WD.N, 5) for x in range(0, G.WD.N, 5)
                        for n in (sum(len(G.saucer_tiles(x, z, k)) for k in range(L.TILESZ)),) if n]
    tx, tz, _ = rnd.choice(SAUCER_VIEWS)
    camx, camz = tx * 256 + rnd.randrange(256), tz * 256 + rnd.randrange(256)
    alt = G.L.HMAP[(tz + 4) & G.L.MASK][tx & G.L.MASK] + rnd.randrange(10, 120)
    spin = rnd.randrange(65536)                 # (their heights change with the world's ticks)
    out = {"spin": spin}
    if rnd.random() < 0.7:                      # right at one: the craft's tile near the saucer's
        near = [(c, t, h, k) for k in range(G.L.TILESZ) for c, t, h, _ in G.saucer_tiles(tx, tz, k)]
        c, t, h, k = rnd.choice(near)
        ground = G.L.HMAP[(tz + k) & G.L.MASK][t]
        camx = (t - rnd.randrange(-1, 2)) * 256 + rnd.randrange(256)
        camz = (tz + k - 4 + rnd.randrange(-1, 2)) * 256 + rnd.randrange(256)
        alt = ground + G.saucer_hover(h, spin) + rnd.randrange(-30, 31)
        if rnd.random() < 0.6:                  # a shot in it, or beside it, and the saucer hit before
            sx = (t + rnd.randrange(-1, 2)) * 256 + rnd.randrange(256)
            sz = (tz + k + rnd.randrange(-1, 2)) * 256 + rnd.randrange(256)
            sa = (ground + G.saucer_hover(h, spin) + rnd.randrange(-35, 36)) * 256 + rnd.randrange(256)
            shots = list(G.NO_SHOTS)
            shots[rnd.randrange(G.SHOTS)] = (sx, sz, sa, rnd.randrange(-3, 4), rnd.randrange(-3, 4), 0, 20)
            out["shots"] = tuple(shots)
            sd = [(rnd.randrange(64), rnd.randrange(64)) for _ in range(8)]
            bx, bz = t >> 3 & 63, (tz + k) >> 3 & 63
            sd[(bx ^ bz) & 7] = (bx | rnd.randrange(3) << 6, bz)      # (no hits, one or two)
            out["sd"] = tuple(sd)
        elif rnd.random() < 0.7:                # shot down, bursting
            sd = [(rnd.randrange(64), rnd.randrange(64)) for _ in range(8)]
            bx, bz = t >> 3 & 63, (tz + k) >> 3 & 63
            sd[(bx ^ bz) & 7] = (bx | 3 << 6, bz)
            out["sd"] = tuple(sd)
            out["boom"] = (rnd.randrange(1, G.BOOM_T + 1), bx, bz)
    out.update({"x": camx << 8 & G.POS_MASK, "z": camz << 8 & G.POS_MASK, "alt": alt * 256, "mode": G.F.FLYING})
    return out


def pose(rnd, n):
    """A random moment of a flight; every third one low over the pad, slow enough to land or not."""
    F = G.F
    state = G.start()
    state["x"], state["z"] = rnd.randrange(G.POS_MASK + 1), rnd.randrange(G.POS_MASK + 1)
    state["pad"] = rnd.randrange(len(G.PADS))
    if n % 5 == 3:                              # beside and into an object
        state.update(near_object(rnd))
    if n % 5 in (2, 4):                         # saucers in sight, often right at one
        state.update(near_saucer(rnd))
    if n % 5 == 1:                              # about an island: land, coast and sea
        cx, cz, r = rnd.choice(G.WD.ISLANDS)[:3]
        state["x"] = int((cx + rnd.uniform(-1.2, 1.2) * r) * G.WD.K * 65536) & G.POS_MASK
        state["z"] = int((cz + rnd.uniform(-1.2, 1.2) * r) * G.WD.K * 65536) & G.POS_MASK
    state["mode"] = rnd.choice((F.FLYING, F.FLYING, F.FLYING, F.LANDED, F.CRASHED))
    state["alt"] = rnd.randrange(20 * 256, F.ALT_MAX * 256)
    state["vx"], state["vz"] = rnd.randrange(-900, 901), rnd.randrange(-900, 901)
    state["vy"] = rnd.randrange(-500, 401)
    state["yaw"], state["tilt"] = rnd.randrange(256), rnd.randrange(0, SH.TILTMAX + 1, SH.TSTEP)
    state["timer"] = rnd.choice((1, 2, rnd.randrange(1, F.CRASH_FRAMES), F.CRASH_FRAMES - rnd.randrange(1, G.BOOM_T + 2)))
    state["fuel"] = rnd.choice((F.FUEL_MAX, rnd.randrange(F.FUEL_MAX + 1), rnd.randrange(8), 0))
    if n % 3 == 0:                              # around the pad, near its ground
        pad = rnd.choice((0, rnd.randrange(len(G.PADS))))
        dx, dz = ((G.PADS[pad][k] - G.PADS[0][k]) << 16 for k in (0, 1))
        state["x"] = ((F.STARTX << 8) + dx + rnd.randrange(-90000, 90000)) & G.POS_MASK
        state["z"] = ((F.STARTZ << 8) + dz + rnd.randrange(-90000, 90000)) & G.POS_MASK
        state["mode"] = F.FLYING
        state["alt"] = (G.PADS[pad][2] + F.GEAR) * 256 + rnd.randrange(0, 600)
        state["vx"], state["vz"] = rnd.randrange(-300, 301), rnd.randrange(-300, 301)
        state["vy"] = rnd.randrange(-260, 0)
        state["tilt"] = rnd.choice((0, 0, 2, 4, 6, 8))
    # the game: any pads visited, any lives and score; sometimes about to start anew
    state["visited"] = rnd.choice((1, rnd.randrange(512) | 1, 511 ^ 1 << rnd.randrange(1, 9)))
    state["target"] = rnd.choice([i for i in range(9) if not state["visited"] >> i & 1] or [G.GM.NONE])
    state["lives"] = rnd.randrange(state["mode"] != F.CRASHED, G.GM.LIVES + (state["mode"] != F.CRASHED))
    state["score"], state["bonus"] = rnd.randrange(9000), rnd.randrange(G.GM.BONUS + 1)
    state["sub"] = rnd.randrange(G.GM.BONUS_TICKS)
    state["win"] = rnd.choice((0, 0, 0, 0, 1, 2, rnd.randrange(1, G.GM.WIN_TICKS)))
    # what the sound has kept: any last mode and pads, a tune halfway or none
    state["snd"] = dict(state["snd"], mode=rnd.choice((F.FLYING, F.LANDED, F.CRASHED)),
                        visited=rnd.choice((1, state["visited"])), beep=rnd.randrange(256),
                        at=rnd.choice([G.SD.NONE] + [at for at in range(len(G.SD.DATA)) if at in G.SD.START.values()]),
                        left=0, ctrl=rnd.choice((0x11, 0x81)))
    if state["snd"]["at"] != G.SD.NONE and rnd.random() < 0.5:
        state["snd"].update(at=state["snd"]["at"] + 3, left=rnd.randrange(4))
    state["rng"] = rnd.randrange(1, 256)
    if n % 5 not in (2, 4):                     # (near_saucer has set it)
        state["spin"] = rnd.randrange(65536)
    # shots in the air about the craft, some of them about to leave the tiles or to hit the ground
    mask = G.L.MAPN * 256 - 1
    state["cool"] = rnd.randrange(G.SHOT_COOL + 1)
    state["shots"] = tuple((((state["x"] >> 8) + rnd.randrange(-1700, 1700)) & mask,
                            ((state["z"] >> 8) + rnd.randrange(-500, 3300)) & mask,
                            min(65535, max(0, state["alt"] + rnd.randrange(-12000, 6000))),
                            rnd.randrange(-119, 119), rnd.randrange(-119, 119), rnd.randrange(-2000, 2000),
                            rnd.randrange(1, G.SHOT_LIFE + 1)) if rnd.random() < 0.6 else G.SHOT_DEAD
                           for _ in range(G.SHOTS))
    state["plume"] = tuple((rnd.randrange(48), rnd.randrange(84), rnd.randrange(-5, 6), rnd.randrange(-2, 9),
                            rnd.randrange(1, G.PL.LIFE + 1)) if rnd.random() < 0.6 else G.PL.DEAD
                           for _ in range(G.PL.NP))
    if state["mode"] == F.CRASHED:              # (a wreck does not move: only the crash sets this mode)
        state["vx"] = state["vz"] = state["vy"] = 0
    return state


def check_windows(machine, what):
    """The window of the world (world.asm) against the world itself, every byte of it."""
    mem, labels = machine.mem, machine.labels
    ram = lambda a: list.__getitem__(mem, a)        # under the I/O, whatever $01 shows
    wx, wz = (mem[labels[n]] | mem[labels[n] + 1] << 8 for n in ("wx", "wz"))
    for z in range(wz, wz + 16):
        for x in range(wx, wx + 16):
            at = (z & 15) * 16 + (x & 15)
            pad = 0x80 * G.WD.is_pad(x & G.L.MASK, z & G.L.MASK)
            assert (ram(0xD000 + at), ram(0xD100 + at)) == (G.WD.HEIGHTS[z & G.L.MASK][x & G.L.MASK], pad), \
                "%s: height window wrong at tile (%d, %d)" % (what, x, z)

def solid_saucers(count):
    """The craft flies into saucers (all sizes) and out of their boxes: a crash exactly where the
    reference says, and not elsewhere."""
    machine = build()
    labels = machine.labels
    rnd = random.Random(11)
    crashes = misses = n = 0
    while crashes < count or misses < count:
        n += 1
        state = pose(rnd, 0)
        state.update(near_saucer(rnd), vx=0, vy=0, vz=0, mode=G.F.FLYING, timer=0)
        floor = G.saucer_floor(state)
        if floor is None and misses >= count or floor is not None and crashes >= count:
            continue
        if floor is not None and G.advance(state, 0)["mode"] != G.F.CRASHED:
            continue
        want = G.advance(state, 0)
        machine.mem[labels["joyinj"]] = 0xFF
        put(machine, state)
        machine.mem[labels["m_dirty"]] = 1
        machine.run_to(labels["frame_done"])
        check_state(machine, want, "solid %d %s" % (n, state))
        compare(buffer(machine), expected(want), "solid %d %s" % (n, want))
        crashes, misses = crashes + (floor is not None), misses + (floor is None)
    print("saucers are solid: %d crashes into them and %d flights past them, exact" % (crashes, misses))


def shoot_saucers(count):
    """Shots hit saucers: the table, the shot gone, the saucer that has had three hits no longer in the picture."""
    machine = build()
    labels = machine.labels
    rnd = random.Random(13)
    hits = kills = n = 0
    while hits < count or kills < count:
        n += 1
        state = pose(rnd, 0)
        state.update(near_saucer(rnd), vx=0, vy=0, vz=0, timer=0)
        want = G.advance(state, 0)
        if want["sd"] == state["sd"]:
            continue
        killed = any(a >= 0xC0 and b != 0xC0 for (a, b), (c, d) in zip(want["sd"], state["sd"]) if (a, b) != (c, d))
        if killed and kills >= count or not killed and hits >= count:
            continue
        machine.mem[labels["joyinj"]] = 0xFF
        put(machine, state)
        machine.mem[labels["m_dirty"]] = 1
        machine.run_to(labels["frame_done"])
        check_state(machine, want, "shoot %d %s" % (n, state))
        compare(buffer(machine), expected(want), "shoot %d %s" % (n, want))
        hits, kills = hits + (not killed), kills + killed
    print("saucers are shot at: %d hits and %d brought down, exact" % (hits, kills))


def bursting(rnd, n):
    """A moment of a flight near a saucer shot down and still bursting."""
    while True:
        state = pose(rnd, 2)
        if state["boom"][0] and any(e is not None for k in range(L.TILESZ)
                                    for *_, e in G.saucer_tiles(G.F.cam_x(state) >> 8, G.F.cam_z(state) >> 8, k,
                                                                state["sd"], state["boom"])):
            state["boom"] = (G.BOOM_T - n % G.BOOM_T,) + state["boom"][1:]      # every age in turn
            return state


def poses(count, make=None, what="poses"):
    machine = build()
    labels = machine.labels
    rnd = random.Random(5)
    seen = {}
    for n in range(count):
        state = (make or pose)(rnd, n)
        joy = rnd.choice((0, 0, UP, DOWN, LEFT, RIGHT, FIRE, FIRE | UP, FIRE | LEFT, UP | RIGHT))
        if n % 2:
            joy |= G.JOY_SHOT
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        want = G.advance(state, joy)
        put(machine, state)
        machine.mem[labels["m_dirty"]] = 1
        machine.run_to(labels["frame_done"])
        check_state(machine, want, "pose %d %s joy %d" % (n, state, joy))
        check_windows(machine, "pose %d" % n)
        compare(buffer(machine), expected(want), "pose %d %s" % (n, want))
        check_text(machine, want, "pose %d %s" % (n, want))
        seen[MODES[want["mode"]]] = seen.get(MODES[want["mode"]], 0) + 1
        if want["boom"][0] and any(e is not None for k in range(L.TILESZ)
                                   for *_, e in G.saucer_tiles(G.F.cam_x(want) >> 8, G.F.cam_z(want) >> 8, k, want["sd"], want["boom"])):
            seen["a saucer bursting"] = seen.get("a saucer bursting", 0) + 1
        if want["mode"] == G.F.CRASHED and G.F.CRASH_FRAMES - G.BOOM_T <= want["timer"] < G.F.CRASH_FRAMES:
            seen["the craft bursting"] = seen.get("the craft bursting", 0) + 1
    print("%s: %d pictures and states exact (%s)" % (what, count, ", ".join("%s %d" % kv for kv in sorted(seen.items()))))


def buttons():
    """The controls (guns.asm): the stick and the keyboard together."""
    machine = build()
    labels, mem, mpu = machine.labels, machine.mem, machine.mpu
    mem[labels["joyinj"]] = 0xFF
    list.__setitem__(mem, 1, 0x35)

    # the first picture: the start screen leaves port A at a column of the keyboard, which connects other POTs
    first = machine_of(*assemble("land_test", TEST=1))
    first.run_to(first.labels["start_up"], 1_000_000)
    first.mem[0xDC00], first.mem.pots[1] = 0x7F, (0, 0)
    first.run_to(first.labels["main_loop"], 100_000_000)
    first.run_to(first.labels["buttons"])
    assert first.mem[first.labels["second"]] & 0x80, "the first picture sees a second button nobody holds"

    def call(label):
        back = 0x0200                               # a return address nothing else runs at
        for byte in ((back - 1) >> 8, (back - 1) & 0xFF):
            mem[0x100 + mpu.sp] = byte
            mpu.sp = (mpu.sp - 1) & 0xFF
        mpu.pc = labels[label]
        while mpu.pc != back:
            mpu.step()

    def joyval(stick=0xFF, keys=(), pots=(255, 255)):
        mem.stick, mem.keys, mem.pots[2] = stick, set(keys), pots
        mpu.processorCycles += POT_SETTLE           # a picture between two looks at the second button ...
        if "pots" in labels:
            call("pots")
        got = None
        for tick in range(2):                       # ... and two ticks of the world right after each other
            call("buttons")
            assert got in (None, mem[labels["joyval"]]), "the second tick of a picture reads something else"
            got = mem[labels["joyval"]]
        return got

    # the keys, in the order of joyval's bits: W up, S down, A left, D right, = the engine, RETURN the guns,
    # SPACE (bit 6)
    keys = ((1, 1), (1, 5), (1, 2), (2, 2), (6, 5), (0, 1), (7, 4))
    # (The stick's lines are the keyboard's columns: pushed together with a key they make phantom keys, as
    # on the real machine. So the stick and the keys are checked each alone.)
    joyval()
    mem.pots[1] = (64, 3)                       # a mouse or paddles in port 1 change nothing
    for way in range(16):                       # every state of the stick's four lines, with the button or without
        for button in (0, 1):
            for pots in ((255, 255), (3, 255), (255, 3), (0, 0), (127, 255), (255, 127), (128, 128)):
                got = joyval(0xFF & ~way & ~(button << 4), pots=pots)
                second = min(pots) < 128                # on POT X or POT Y: the guns
                assert got == way | button << 4 | second << 5, \
                    "stick %02x button %d pots %s: joyval %02x" % (way, button, pots, got)
    for down in range(128):                     # every set of the seven keys
        got = joyval(0xFF, [k for i, k in enumerate(keys) if down >> i & 1])
        assert got == down, "keys %02x: joyval %02x" % (down, got)
        assert joyval(0xFF, [k for i, k in enumerate(keys) if down >> i & 1], (255, 3)) == down | 32
    for other in ((1, 6), (0, 0), (7, 0), (2, 1), (7, 7), (0, 4)):    # E, DEL, 1, R, RUN/STOP, F1: nothing
        assert joyval(keys=[other]) == 0, "the key %s does something" % (other,)
    print("controls: the stick and W A S D (move), = or the button (engine), RETURN or a second button (guns), SPACE (bit 6)")


def script(kind, n, state, rnd, held):
    """The joystick for picture n of a flight: moves(), with the guns firing in stretches."""
    guns = G.JOY_SHOT if kind != "land" and n // 20 % 3 != 2 else 0
    return moves(kind, n, state, rnd, held & ~G.JOY_SHOT) | guns


def moves(kind, n, state, rnd, held):
    if kind == "land":                          # up, then down again gently: fire while sinking too fast
        if n < 14:
            return FIRE
        return FIRE if state["vy"] < -110 else 0
    if kind == "tour":                          # stay up and fly far: the windows stream, the world wraps
        way = (UP | RIGHT, UP | RIGHT, LEFT, DOWN | LEFT, UP, DOWN | RIGHT)[n // 60 % 6]
        return way | (FIRE if state["alt"] < 210 * 256 and state["vy"] < 100 else 0)
    if kind == "crash":                         # up and down again sliding sideways: it breaks
        return FIRE if n % 90 < 14 else LEFT
    if n % 12 == 0:
        return rnd.choice((0, UP, LEFT, RIGHT, FIRE, FIRE, FIRE, FIRE | UP, FIRE | UP, FIRE | LEFT,
                           FIRE | RIGHT, FIRE | DOWN, UP | RIGHT))
    return held


def flight(pictures, seed, kind="random"):
    """A flight by joystick moves from the pad."""
    machine = build()
    labels = machine.labels
    rnd = random.Random(seed)
    state, joy = G.start(), 0
    if kind == "tour":                          # begin high up, just short of the world's seam
        state = dict(state, mode=G.F.FLYING, x=506 << 16, z=504 << 16, alt=200 * 256)
        put(machine, state)
        machine.mem[labels["m_dirty"]] = 1
    one, two, records = [], [], 0
    tiles = [set(), set()]
    events = {"took off": 0, "landed": 0, "crashed": 0}
    for n in range(pictures):
        joy = script(kind, n, state, rnd, joy)
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        before = state["mode"]
        state = G.advance(state, joy)
        one.append(machine.run_to(labels["phase2"]))
        two.append(machine.run_to(labels["frame_done"]))
        stats = dict(polygons=0, rows=0, bytes=0, records=0)
        check_state(machine, state, "flight %s %d picture %d" % (kind, seed, n))
        check_windows(machine, "flight %s %d picture %d" % (kind, seed, n))
        for i, k in enumerate("xz"):
            tiles[i].add(state[k] >> 16)
        compare(buffer(machine), expected(state, stats), "flight %s %d picture %d %s" % (kind, seed, n, state))
        check_text(machine, state, "flight %s %d picture %d %s" % (kind, seed, n, state))
        records = max(records, stats["records"])
        if state["mode"] != before:
            key = {G.F.FLYING: "took off", G.F.LANDED: "landed", G.F.CRASHED: "crashed"}[state["mode"]]
            events[key] += 1
    print("flight %s %d: %d pictures and states exact, at most %d spans in a row (32 fit); %s"
          % (kind, seed, pictures, records, ", ".join("%s %d" % kv for kv in events.items())))
    for name, v in (("phase 1 (world, edges, lists)", one), ("phase 2 (clear and fill)", two)):
        print("    %-30s min %d avg %d max %d" % (name, min(v), sum(v) // len(v), max(v)))
    print("    free between two displays about %d" % FREE)
    print("    tile columns seen %d, rows %d (of %d)" % (len(tiles[0]), len(tiles[1]), G.L.MAPN))
    assert records <= 32 and max(two) < FREE
    return events


def mission():
    """A whole game: all nine pads, the win, then crashes until no life is left."""
    F, machine = G.F, build()
    labels = machine.labels
    state = G.start()
    count, worst, tunes = [0], [0], set()

    def picture(joy=0):
        nonlocal state
        machine.mem[labels["joyinj"]] = ~joy & 0xFF
        state = G.advance(state, joy)
        worst[0] = max(worst[0], machine.run_to(labels["phase2"]))
        machine.run_to(labels["frame_done"])
        count[0] += 1
        check_state(machine, state, "mission picture %d" % count[0])
        tunes.update(name for name, at in G.SD.START.items() if state["snd"]["at"] == at + 3)
        compare(buffer(machine), expected(state), "mission picture %d %s" % (count[0], state))
        check_text(machine, state, "mission picture %d %s" % (count[0], state))

    def over(i, height):
        nonlocal state
        p = G.PADS[i]
        dx, dz = ((p[k] - G.PADS[0][k]) << 16 for k in (0, 1))
        state = dict(state, mode=F.FLYING, x=((F.STARTX << 8) + dx) & G.POS_MASK,
                     z=((F.STARTZ << 8) + dz) & G.POS_MASK, alt=(p[2] + F.GEAR + height) * 256,
                     vx=0, vz=0, vy=0, tilt=0, yaw=0)
        put(machine, state)

    def land(i):
        over(i, 6)
        for _ in range(40):
            picture()
            if state["mode"] == F.LANDED:
                return
        raise AssertionError("no landing on pad %d" % (i + 1))

    def crash(i):
        over(i, 90)
        for _ in range(200):
            picture()
            if state["mode"] == F.CRASHED:
                break
        assert state["mode"] == F.CRASHED, "no crash"
        lives = state["lives"]
        for _ in range(60):
            picture()
            if state["mode"] != F.CRASHED:
                return lives
        raise AssertionError("no new start after the crash")

    for i in range(1, 9):
        land(i)
        assert state["visited"] == (2 << i) - 1, bin(state["visited"])
        if i == 2:                              # on a pad visited before: only a thud
            land(1)
        if i == 4:
            assert crash(6) == 2 and state["pad"] == 4 and state["visited"] == 31, state     # back on pad 5
    assert state["target"] == G.GM.NONE and state["win"], state
    score = state["score"]
    for _ in range(G.GM.WIN_TICKS // G.TICKS + 2):
        picture()
    assert state["visited"] == 1 and state["score"] == 0 and state["lives"] == 3, state
    print("mission: all nine pads, score %d, then a new game" % score)
    land(1)
    lives = [crash(3) for _ in range(3)]
    assert lives == [2, 1, 0] and state["visited"] == 1 and state["lives"] == 3 and state["pad"] == 0, (lives, state)
    assert tunes == set(G.SD.TUNES), "tunes heard: %s" % sorted(tunes)
    print("mission: every tune heard; three crashes, then a new game; %d pictures and states exact, phase 1 max %d" % (count[0], worst[0]))


def check_badlines(before, writes):
    """The writes of $d011 in one display: no bad line can happen from the bar's text to the gauge's
    (so none in the picture or in the gaps around it), and the gauge's first line is one. Returns
    what $d011 is left at. (The writes' lines count on over the frames: the first interrupt after the
    start is taken late, and waits for the next frame's picture.)"""
    frame = writes[-1][0] // FRAME * FRAME
    # (A display whose interrupt was taken late, only the first one, writes $d011 in the frame before its
    # picture, and until the lines of the lock bad lines may happen there. Not checked in that one picture.)
    late = [w for w in writes if w[0] < frame]
    assert len(late) <= 1 and all(v == 0x18 | TOPLINE & 7 for _, _, v in late), late
    for line in TEXT_ROWS_AT + tuple(range(TEXT_ABOVE_END, TEXT_BELOW + 1)):
        if late and line < TOPLINE - 5:
            continue
        seen = {([before] + [v for at, c, v in writes if (at, c) < (frame + line, BADLINE_FROM)])[-1]}
        seen |= {v for at, c, v in writes if at == frame + line and BADLINE_FROM <= c < BADLINE_TO}
        if line < TEXT_BELOW and line not in TEXT_ROWS_AT:
            assert all(v & 7 != line & 7 for v in seen), "line %d can be a bad line: $d011 %s" % (line, seen)
        else:
            assert seen == {0x1B}, "no text row starts at line %d: $d011 %s" % (line, seen)
    return writes[-1][2]


def whole_program(pictures, phase, joy):
    """The real build flown with a held joystick, the display interrupt cutting into it."""
    prg, labels = assemble("land")
    machine = machine_of(prg, labels)
    mem, mpu = machine.mem, machine.mpu
    mem[labels["check_machine"]] = 0x60                  # the start screen: test_start.py
    mem[labels["ntsc"]] = int(NTSC)
    machine.run_to(labels["booted"], 100_000_000)        # the start-up (the world into the REU)
    mpu.processorCycles = 0
    want = {bytes(G.W * LINES): -1}
    state = G.start()
    ticks = []                                           # of the world, picture by picture
    flag, inside, writes, shown, last = False, False, [], [], phase
    drawing, longest, cut, held = None, 0, 0, False
    low_sp = 255                        # the stack's deepest point: the code in its page ends at STACK_LOW
    videoframes = 2 * pictures
    scroll, scrolls = 0x1B, []          # $d011 as the program left it, and every write of the display's
    while len(shown) < videoframes:
        now = mpu.processorCycles // LINE + phase
        while last < now:
            last += 1
            if last % FRAME == IRQLINE:
                flag = True
        assert now < phase + FRAME * (videoframes + 8), "no picture any more: shown %s" % shown
        # the VIC's registers are there whatever $01 shows: read them past the banking
        if flag and not mpu.p & 4 and mem.io[0x01A] & 1 and not inside:
            for byte in (mpu.pc >> 8, mpu.pc & 0xFF, mpu.p & ~0x10 & 0xFF):
                mem[0x100 + mpu.sp] = byte
                mpu.sp = (mpu.sp - 1) & 0xFF
            mpu.p |= 4
            mpu.pc = mem[0xFFFE] | mem[0xFFFF] << 8
            mpu.processorCycles += 7
            inside, writes, stamps = True, [], []
            cut += drawing is not None
        pc = mpu.pc
        low_sp = min(low_sp, mpu.sp)
        if not inside:
            if pc == labels["main_loop"]:
                if not held:
                    mem[labels["joyinj"]], held = ~joy & 0xFF, True
                if len(ticks) < pictures:       # the picture that starts here: what it should show
                    ticks.append(mem[labels["wticks"]])
                    state = G.advance(state, joy, ticks[-1])
                    want[bytes(v for row in G.picture(state)[FIRSTROW:] for v in row)] = len(ticks) - 1
            if pc == labels["phase2"] and drawing is None:
                drawing = mpu.processorCycles
            elif pc == labels["frame_done"] and drawing is not None:
                longest, drawing = max(longest, mpu.processorCycles - drawing), None
        op = mem[pc]
        if op in (0xCC, 0xAD):
            at = mem[pc + 1] | mem[pc + 2] << 8
            line = ((mpu.processorCycles + 3) // LINE + phase) % FRAME
            if at == 0xD012:
                mem[0xD012] = line & 0xFF
            elif at == 0xD011:
                mem[0xD011] = 0x0B | (line >= 256) << 7
        if op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD019 and mpu.a & 1:
            flag = False
        if inside and op == 0x8D and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD011:
            stamp = mpu.processorCycles + 3
            scrolls.append((stamp // LINE + phase, stamp % LINE, mpu.a))     # the line not wrapped
        if inside and op in (0x8D, 0x8E) and (mem[pc + 1] | mem[pc + 2] << 8) == 0xD021:
            writes.append((mpu.a if op == 0x8D else mpu.x) & 15)
            stamps.append(((mpu.processorCycles // LINE + phase) % FRAME, mpu.processorCycles % LINE))
        mpu.step()
        if inside and op == 0x40:
            inside = False
            picture = 1                         # black, the picture, black
            assert stamps[picture] == FIRST_PIXEL, "the picture has moved to %s" % (stamps[picture],)
            rows = stamps[picture:-1:G.W]               # every row starts at the same cycle of its raster line
            assert rows == [(TOPLINE + r, FIRST_PIXEL[1]) for r in range(LINES)], "a row has moved: %s" % rows
            got = bytes(writes[picture:-1])
            assert len(got) == G.W * LINES, "the display wrote %d pixels" % len(got)
            scroll = check_badlines(scroll, scrolls)
            scrolls = []
            assert got in want, "video frame %d shows no complete picture of the flight" % len(shown)
            shown.append(want[got])
    print("    the stack went down to $01%02x; the code in its page ends at $01%02x" % (low_sp, labels["low1_top"] & 255))
    assert low_sp >= (labels["low1_top"] & 255) + 16, "the stack comes within 16 bytes of the code in its page"
    empty = shown.count(-1)
    seen = shown[empty:]
    runs = [seen.count(t) for t in sorted(set(seen))]
    print("whole program, raster from line %d: %s" % (phase, shown))
    print("    longest clear and fill %d cycles; the display fell into it %d times; video frames a picture %s"
          % (longest, cut, sorted(set(runs[1:-1]))))
    # (NTSC's frame is shorter: a heavy picture may take three of them)
    assert cut == 0 and seen == sorted(seen) and set(runs[1:-1]) <= ({2, 3} if NTSC else {2}), (cut, runs)
    # the world's speed: two ticks a picture in PAL, five sixths of a tick a video frame in NTSC
    print("    ticks of the world, picture by picture: %s" % ticks)
    if NTSC:
        assert runs[1:-1] == [2] * len(runs[1:-1])
        assert abs(sum(ticks[2:]) - len(ticks[2:]) * 2 * 5 / 6) < 1, ticks
    else:
        assert set(ticks) == {2}, ticks


def demo_tape(tape, pictures, what="demo"):
    """The demo: the joystick comes from a tape in bank 2 of the REU (pairs: stick bits, ticks). The picture's
    states must be those of the reference run with the same sticks, one for each tick; then the tape ends
    (a zero count) and a new game starts, or a real input ends the demo at once."""
    machine = build()
    labels, mem = machine.labels, machine.mem
    mem.reu[2 << 16:(2 << 16) + len(tape)] = tape
    mem[labels["demo"]] = 1
    sticks = [tape[i] for i in range(0, len(tape), 2) for _ in range(tape[i + 1])]
    state, tick = G.start(), 0
    for n in range(pictures):
        machine.mem[labels["joyinj"]] = 0xFF
        joys = sticks[tick:tick + G.TICKS]
        tick += G.TICKS
        if len(joys) < G.TICKS:
            break
        snd = state["snd"]
        for joy in joys:
            state = G.tick(state, joy)
        height = (state["alt"] >> 8) - (G.F.floor_height(state) + G.F.GEAR)
        state = dict(state, snd=G.SD.sound(snd, state, height))
        machine.run_to(labels["phase2"], 5_000_000)
        machine.run_to(labels["frame_done"], 5_000_000)
        check_state(machine, state, "%s picture %d" % (what, n + 1))
    assert mem[labels["demo"]] == 1, "the demo ended early"
    print("%s: %d pictures, %d ticks of the tape, states exact (score %d)" % (what, n + 1, tick, state["score"]))
    return machine, state


def nmi(machine):
    """The RESTORE key: an NMI where the CPU is."""
    mpu = machine.mpu
    mpu.stPushWord(mpu.pc)
    mpu.stPush((mpu.p | mpu.UNUSED) & ~mpu.BREAK)
    mpu.p |= mpu.INTERRUPT
    mpu.pc = mpu.WordAt(0xFFFA)


def restarted(machine, how):
    """After a restart: the image back from the REU as it was loaded, then the start-up again."""
    labels, mem = machine.labels, machine.mem
    machine.run_to(labels["start_warm"], 5_000_000)
    load, data = machine.image
    got = mem[load:load + len(data)]
    assert got == list(data), "%s: the image differs at $%04x" % (
        how, load + next(i for i in range(len(data)) if got[i] != data[i]))
    assert mem[labels["WARM"]] == 1 and mem[labels["demo"]] == 0, how
    mem.keys = set()
    mem[labels["joyinj"]] = 0xFF
    machine.run_to(labels["main_loop"], 100_000_000)
    assert mem[labels["m_visited"]] == 1 and mem[labels["m_lives"]] == 3, how
    assert mem[labels["f_mode"]] == G.F.LANDED and mem[labels["demo"]] == 0, how


def demo_ends():
    """The end of the tape, the button, = or SPACE ends the demo: the program starts again from its image in
    the REU; a move of the stick changes nothing."""
    for how in ("tape", "stick", "button", "equals", "space"):
        tape = bytes([FIRE | UP, 6, FIRE, 4]) + (bytes([0, 0]) if how == "tape" else bytes([FIRE, 200]))
        machine = build()
        labels, mem = machine.labels, machine.mem
        assert mem[labels["WARM"]] == 0, "a start from the load is not a warm one"
        mem.reu[2 << 16:(2 << 16) + len(tape)] = tape
        mem[labels["demo"]] = 1
        stop = how != "stick"
        last = 5 if how == "tape" else 2                # the tape above has ten ticks: five pictures
        for n in range(last + 1):
            mem[labels["joyinj"]] = 0xFF
            mem.keys = set()
            if n == 2:                                  # the player: a move, the button or SPACE
                if how == "stick":
                    mem[labels["joyinj"]] = ~UP & 0xFF
                elif how == "button":
                    mem[labels["joyinj"]] = ~FIRE & 0xFF
                elif how == "equals":
                    mem.keys = {(6, 5)}
                elif how == "space":
                    mem.keys = {(7, 4)}
            if stop and n == last:
                restarted(machine, how)
                break
            machine.run_to(labels["phase2"], 5_000_000)
            machine.run_to(labels["frame_done"], 5_000_000)
        if stop:
            continue
        assert mem[labels["demo"]] == 1, "the demo is wrong after %s" % how
        assert mem[labels["m_visited"]] == 1 and mem[labels["m_lives"]] == 3, how
    print("demo: the tape's end, the button, = or SPACE starts the program again from the REU; the stick does not")


def restore_key():
    """RESTORE alone changes nothing (the NMI returns with the registers and the banking as they were);
    with RUN/STOP down the program starts again from its image in the REU."""
    machine = build()
    labels, mem, mpu = machine.labels, machine.mem, machine.mpu
    for n in range(3):
        machine.run_to(labels["phase2"], 5_000_000)
        if n == 1:                                      # in the middle of phase 2 ($01 may hide the I/O)
            for _ in range(5000):
                mpu.step()
            pc, regs, bank, sp = mpu.pc, (mpu.a, mpu.x, mpu.y, mpu.p & 0xCF), mem[1], mpu.sp
            nmi(machine)
            machine.run_to(pc, 1000)
            assert (mpu.a, mpu.x, mpu.y, mpu.p & 0xCF) == regs and mem[1] == bank and mpu.sp == sp, "the NMI changed things"
        machine.run_to(labels["frame_done"], 5_000_000)
    mem.keys = {(7, 7)}                                 # RUN/STOP
    nmi(machine)
    restarted(machine, "RUN/STOP + RESTORE")
    print("RESTORE: alone nothing; with RUN/STOP the program starts again from the REU")


def main():
    quick = "--quick" in sys.argv
    buttons()
    poses(12 if quick else 300)
    poses(6 if quick else 32, bursting, "saucers bursting")
    solid_saucers(6 if quick else 40)
    shoot_saucers(4 if quick else 30)
    events = [flight(40 if quick else 160, 1, "land"), flight(40 if quick else 200, 1, "crash"),
              flight(24 if quick else 200, 1)]
    if not quick:
        events.append(flight(200, 2))
    flight(48 if quick else 300, 3, "tour")
    mission()
    demo_ends()
    restore_key()
    demo_tape(bytes([FIRE, 30, FIRE | RIGHT, 40, FIRE | G.JOY_SHOT | UP, 40, 0, 20, FIRE | LEFT, 30]), 20 if quick else 80)
    for key in ("took off", "landed", "crashed"):
        assert any(e[key] for e in events) or quick, "no flight %s" % key
    whole_program(5 if quick else 12, 0, FIRE | UP | G.JOY_SHOT)
    print("OK")


if __name__ == "__main__":
    main()
