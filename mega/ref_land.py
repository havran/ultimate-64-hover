"""Reference of the landscape with the hovercraft in 320 x 144 hires pixels, 16 colours.

The world and the drawing order are ref/lander.py's (view "d": 12 x 12 tiles, CY = 5) with every
screen offset in hires pixels: twice as many, rounded once. The craft is ref/lander_ship.py's model,
drawn as polygons into the same picture (no sprites): after the tile row that holds the nearest
point of its shadow, so nearer land covers it. It flies as ref/lander_fly.py's (thrust, gravity,
drag, landing on the pad, crashing, fuel), without the objects, shots and score. The bar with the
game's state and the fuel gauge are the VIC's text above and under the picture (mission.py), and the
picture's first rows, which nothing reaches, are not shown. The world is world.py's: 1024 x 1024 tiles, islands in a
sea, with several pads. A radar at the picture's top left shows 320 x 320 tiles around the craft and
dots that point to the nearest pad it has not just left.

    python mega\\ref_land.py            writes mega/ref_land.png (a few frames) and prints the load
"""
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "ref"))
import lander as L  # noqa: E402
import lander_fly as F  # noqa: E402
import lander_plume as PL  # noqa: E402
import lander_ship as SH  # noqa: E402
import objects as OBJ
import world as WD  # noqa: E402
import objects as OBJ  # noqa: E402
import mission as GM  # noqa: E402
import sound as SD  # noqa: E402

F.LAND_SCORE = 0           # lander_fly's bonus for a landing: this game scores in arrive() only

# the world is world.py's, not lander.py's 64 x 64: the modules that look things up read it through L
PADS = WD.PADS
L.MAPN, L.MASK, L.HMAP, L.PADH = WD.N, WD.MASK, WD.HEIGHTS, PADS[0][2]
L._pad_tile = WD.is_pad


def tile_level(x, z):
    """(class, level) as lander.py has it, the land shaded harder: the hills are to be seen."""
    kind, level = L.tile_level(x, z)
    if kind == L.LAND:
        here, right = L.HMAP[z][x], L.HMAP[z][(x + 1) & L.MASK]
        level = max(3, min(12, 5 + (right - here) // 2 + here // 16))
    return kind, level


L.TMAP = WD.lazy(lambda x, z: (lambda c, lv: c << 4 | lv)(*tile_level(x, z)))
F.STARTALT = (L.PADH + F.GEAR) * 256
F.STARTX = PADS[0][0] * 256 + WD.PADN * 128                     # tiles past 255: 18 bits
F.STARTZ = PADS[0][1] * 256 + WD.PADN * 128 - F.SHIPREL * 8
POS_MASK = WD.N * 65536 - 1                                     # x and z: 10 bits of tile, 16 below
F.OB.ENABLED = False                # no objects in this landscape: nothing to fly into but the ground
# Sideways the craft flies as briskly as the joystick camera before it (lander.py): the velocities
# lose 1/16 of themselves a frame (they settle in a third of a second) and move the craft seven times
# their value; a landing still wants them small.
SIDE_DRAGSH, SIDE_STEP = 4, 7
F.LAND_VH = 150
CAM_OVER = 90               # the camera stays this much over the ground under the craft


def floor_height(s):
    """The ground under the craft, lifted by the object it is over: flying into one is a crash."""
    x, z, fx, fz = F.craft_cell(s)
    return F.ground_height(s) + OBJ.height_at(OBJ.at(x, z, L.HMAP[z][x]), fx, fz)


F.floor_height = floor_height


def view(s):
    """(camera height, how far the craft is below the camera): over high hills the camera rises
    (over the ground, not over the objects)."""
    alt = s["alt"] >> 8
    camh = max(F.CAMFLOOR, alt + SH.BELOW, F.ground_height(s) + CAM_OVER)
    return camh, camh - alt


F.view = view

R = L.R
W, H = 320, 144            # 8 rows less than wide.asm: 2 KB more for the program
L.TILESX, L.TILESZ, L.CY, L.CAMH, L.FOGROWS = 12, 12, 5, 170, 2
L.COLUMNS = list(range(6)) + list(range(11, 5, -1))
CX, CY = 160, 2 * L.CY

# dark to light, VIC colour numbers
RAMPS = {
    "land": (9, 5, 13, 7),              # brown, green, light green, yellow
    "sea": (6, 14, 3),                  # blue, light blue, cyan
    "pad": (11, 12, 15, 1),             # greys
    "craft": (11, 12, 15, 1),
    "glass": (6, 14, 3),
    "roof": (9, 2, 10, 7),
    "autumn": (9, 8, 7),                # brown, orange, yellow
    "violet": (11, 4, 10),              # dark grey, purple, light red
}
CLASS = {L.LAND: "land", L.SEA: "sea", L.PAD: "pad"}
SEA_UP = 4                          # the sea's levels this much up its ramp: blue, not black
BLACK = 0
GLASS_LEVEL = 6                     # windows and nozzles
TICKS = 2                           # video frames (ticks of the world) a picture
# the radar: RADAR_W x RADAR_D cells, a pixel a cell, the far rows on top; the craft stays in row
# RADAR_J and column RADAR_W / 2
RADAR_W, RADAR_D, RADAR_J = 40, 40, 20      # in cells of 4 x 4 tiles, a pixel each
RADAR_X, RADAR_Y = 0, GM.HUD_H
RADAR_PAD, RADAR_SEA, RADAR_LOW, RADAR_MID, RADAR_HIGH = 1, 6, 13, 5, 9
RADAR_MID_FROM, RADAR_HIGH_FROM = 30, 65        # heights of a tile's near left corner
RADAR_MARK = 10                                 # light red: the craft
RADAR_DOT, RADAR_DOTS = 1, (6, 10, 14)          # white dots at these distances towards a pad
RADAR_NEAR = 18                                 # a pad this close gets a dot of its own
WAVE = 2                        # every other sea tile this many levels darker: the sea is seen to move
# the exhaust: ref/lander_plume.py's particles, each 2 x 1 pixels, from the craft's centre
PL_OX, PL_OY = CX - PL.EX2, PL.DY - SH.CVY      # where the particles' (0, 0) is, from (0, centre row)
PL_ROOM = 26                # a row with this many spans takes no particle: the craft's still have to fit
PL_WHITE, PL_YELLOW, PL_DARK = ("craft", 12), ("land", 12), ("craft", 3)
SPANS = 32                  # a row's list
# the guns: a barrel on each wing, (base, tip) in the model's units, and what they fire
BARRELS = [tuple(int(round(c * SH.SCALE)) for c in p)
           for x in (-44, 44) for p in ((x, 3, 16), (x, 3, 41))]
BARREL_COLOUR = ("craft", 10)
# joyval's bits: 16 (L.JOY_FIRE) is the engine, on the joystick's button; the E key fires
JOY_SHOT = 32
SHOTS = 8                   # two a volley, one from each barrel
EXPLODE_EMIT = 8            # particles a tick, for three ticks
SHOT_LIFE = 32              # ticks
SHOT_COOL = 8               # ticks between two volleys
SHOT_COLOUR = ("craft", 15)
SHOT_HALFW = L.TILESX // 2 * L.T        # a shot leaving the drawn tiles is gone
SHOT_DEAD = (0, 0, 0, 0, 0, 0, 0)       # x, z (tiles 8.8), alt (units 8.8), vx, vz, vy, life
NO_SHOTS = (SHOT_DEAD,) * SHOTS
# the saucers: spinning over the land, each over its own tile, climbing and sinking. The world is cut into blocks of 8 x 8 tiles; a
# hash of the block says whether it holds one (about every second block) and on which tile.
# The height over the tile's ground by the size (1, 2, 3): the lowest, and how far up from there. A saucer
# goes smoothly from one random height to the next: 64 ticks each for the small ones, 85, 128 for the big.
# (Lowest: a craft standing on a pad is out of reach, and the big ones' sparks stay over the ground.)
SAUCER_LOW = (28, 36, 49)
SAUCER_RISE = (82, 70, 56)
SAUCER_TOP, SAUCER_BOT = 4, 10      # the apexes over and under the rim
SAUCER_SHIFT = 3                    # the rim's radius is SIN >> 3: 16, a tile across
SAUCER_RING = 8
SAUCER_HP = 3                  # shots to bring one down
SAUCER_POINTS = 100         # a size 3 pays this, a size 2 twice, the small size 1 (the hardest to hit) three times
EMPTY_SD = ((0, 0),) * 8            # the table of the damaged ones: (bx | hits << 6, bz) by (bx ^ bz) & 7
SAUCER_REACH = 9                    # the craft's centre crashes this far (m times) over or under a saucer's middle
# A saucer shot down bursts for BOOM_T ticks (one at a time), and so does a crashed craft (after the
# picture that still shows it): first it implodes, IMP_T ticks, pulled towards its middle (halved every two
# ticks; the saucer white, with no shadow), then sixteen sparks fly out of the middle, each a line two
# pixels thick from R0 + s to R0 + s + LEN - s / 2 (s: the sparks' age), white, yellow, orange, red.
# They fly across the view, x as far as the radius and up or down half that: a saucer's in the world at its
# depth (its hash turning them, all times its size), the craft's on the screen.
BOOM_T = 24
IMP_T = 8
IMP_COLOURS = (("craft", 12), ("craft", 9))
SPARKS = 16
SPARK_COLOURS = (("craft", 12), ("roof", 12), ("autumn", 8), ("roof", 6))      # by the sparks' age >> 2
SC_SPARK_R0, SC_SPARK_LEN = 5, 20   # world units, times the size: at most 99 out (no lower than the ground)
CR_SPARK_R0, CR_SPARK_LEN = 12, 44  # pixels: at most 64 out (y stays within a byte)
NO_BOOM = (0, 0, 0)                 # ticks left, bx, bz


def saucer_size(h):
    """1, 2 or 3 times as big: half of them the smallest, a quarter each of the others."""
    return max(1, WD.NOISE[h] >> 6)


def saucer_hover(h, ticks):
    """The height over the ground of the saucer with the hash h at a tick of the world (16 bits)."""
    m = saucer_size(h)
    t = ticks * (5 - m) + h & 0xFFFF
    key = (t >> 8) + h
    a, b = WD.NOISE[key & 255], WD.NOISE[(key + 1) & 255]
    a, b = a >> 1 | (key & 1) << 7, b >> 1 | (key + 1 & 1) << 7     # the lower half and the upper in turn: never idle
    s = R.SIN[((t & 255) >> 1) + 192 & 255] + 128               # slowly away from one, slowly up to the other
    way = abs(b - a) * s >> 8
    return SAUCER_LOW[m - 1] + ((a + way if b >= a else a - way) * SAUCER_RISE[m - 1] >> 8)


# (ramp, level) of the sectors, which alternate: the upper faces, the lower ones, the shadow
SAUCER_TOP_COLOURS = (("craft", 13), ("violet", 9))
SAUCER_BOT_COLOURS = (("craft", 6), ("violet", 5))
SAUCER_SHADOW = ("craft", 0)
SAUCER_XOR = 0x55                   # the hash is not the objects' for the same block


def saucer_dead(sd, bx, bz):
    """Shot down: the block's entry of the table (eight, by bx ^ bz) is its own and has three hits."""
    a, b = sd[(bx ^ bz) & 7]
    return b == bz and a & 63 == bx and a >= SAUCER_HP << 6


def saucer_tiles(camtx, camtz, k, sd=EMPTY_SD, boom=None):
    """[(column, tile x, hash, e)] of the saucers on row k of the view (three blocks reach across it); e: the
    age of the burst of one shot down (boom), else None. Without boom the ones shot down are left out."""
    oz = (camtz + k) & L.MASK
    x0 = (camtx - L.TILESX // 2) & L.MASK
    out = []
    for j in range(3):
        bx = ((x0 >> 3) + j) & 63
        h = WD.NOISE[(WD.NOISE[bx ^ SAUCER_XOR] + (oz >> 3)) & 255]
        if not h & 0x80 or h >> 3 & 7 != oz & 7:
            continue
        e = None
        if saucer_dead(sd, bx, oz >> 3 & 63):
            if not (boom and boom[0] and tuple(boom[1:]) == (bx, oz >> 3 & 63)):
                continue
            e = BOOM_T - boom[0]
        tx = bx << 3 | h & 7
        c = (tx - x0) & L.MASK
        if c < L.TILESX and L.HMAP[oz][tx]:         # not over the sea
            out.append((c, tx, h, e))
    return out


def saucer_place(camx, camz, camh, k, c, tx, h, spin):
    """(the saucer's height, its ground, project(dx, dz, high) -> a screen point)."""
    fx, fz = (camx & 255) * L.T >> 8, (camz & 255) * L.T >> 8
    ground = L.HMAP[((camz >> 8) + k) & L.MASK][tx]
    alt = ground + saucer_hover(h, spin)
    relx = c * L.T - (L.TILESX // 2 * L.T - L.T // 2) - fx          # the tile's middle
    zb = L.ZNEAR + k * L.T + L.T // 2 - fz

    def project(dx, dz, high):
        assert 0 <= high < 256 and -128 <= dx < 128 and -128 <= dz < 128
        r = L.RECIPZ[zb + dz]
        x, d = relx + dx, camh - high
        off, dy = min(abs(x), 255) * r >> 7, abs(d) * r >> 7     # (|x| beyond a byte: a spark's end)
        assert abs(d) < 256
        return CX + (-off if x < 0 else off), CY + (-dy if d < 0 else dy)
    return alt, ground, project


def saucer_points(camx, camz, camh, k, c, tx, h, spin, e=None):
    """The saucer's screen points: the rim (8), the top, the bottom, and four of the shadow; imploding
    (e: its age) all pulled towards its middle."""
    alt, ground, project = saucer_place(camx, camz, camh, k, c, tx, h, spin)
    phase = (2 * spin + h) & 255
    m = saucer_size(h)
    pull = 0 if e is None else e >> 1
    ring = []
    for i in range(SAUCER_RING):
        a = (32 * i + phase) & 255
        ring.append((m * (R.SIN[(a + 64) & 255] >> SAUCER_SHIFT) >> pull, m * (R.SIN[a] >> SAUCER_SHIFT) >> pull))
    return ([project(dx, dz, alt) for dx, dz in ring], project(0, 0, alt + (m * SAUCER_TOP >> pull)),
            project(0, 0, alt + (-m * SAUCER_BOT >> pull)), [project(*ring[i], ground) for i in (0, 2, 4, 6)])


def ssin(a, w):
    """sin a * w >> 7 as the 6502 has it: |sin a| * w >> 7 with sin's sign."""
    v = abs(R.SIN[a & 255]) * w >> 7
    return -v if R.SIN[a & 255] < 0 else v


def spark_lines(seed, s, r0, length):
    """[(angle, its noise, r1, r2)] of the sparks at age s, the last first."""
    r1 = r0 + s
    r2 = r1 + length - (s >> 1)
    out = []
    for i in range(SPARKS - 1, -1, -1):
        noise = WD.NOISE[(seed + i) & 255]
        out.append(((16 * i + (noise & 15)) & 255, noise, r1, r2))
    return out


def line(p, q):
    """barrel() for a spark: both ends near (the 6502 takes the differences from the low bytes)."""
    assert abs(q[0] - p[0]) < 128 and abs(q[1] - p[1]) < 128, (p, q)
    return barrel(p, q)


def saucer_sparks(camx, camz, camh, k, c, tx, h, spin, s, q):
    alt, _, project = saucer_place(camx, camz, camh, k, c, tx, h, spin)
    ramp, level = SPARK_COLOURS[s >> 2]
    m = saucer_size(h)
    for a, _, w1, w2 in spark_lines(h, s, SC_SPARK_R0, SC_SPARK_LEN):
        ends = [project(ssin(a + 64, w), 0, alt + (ssin(a, w) >> 1)) for w in (m * w1, m * w2)]
        yield line(*ends), ramp, L.fogged(level, q)


def craft_centre(below):
    """The screen line of the craft's centre."""
    rb = min(below, SH.RBMAX)
    return CY + (2 * rb * SH.R0 >> 8) + (below * SH.R0 >> 7) - (rb * SH.R0 >> 7)


def craft_sparks(s, below):
    cy = craft_centre(below)
    for a, _, w1, w2 in spark_lines(0, s, CR_SPARK_R0, CR_SPARK_LEN):
        ends = []
        for w in (w1, w2):
            dx, dy = ssin(a + 64, w), abs(R.SIN[a]) * w >> 8
            ends.append((CX + dx, cy + (-dy if R.SIN[a] < 0 else dy)))
        yield (line(*ends),) + SPARK_COLOURS[s >> 2]


def saucers(camx, camz, camh, k, spin, q, sd=EMPTY_SD, boom=NO_BOOM):
    """The polygons of the saucers on row k: the shadow, the lower faces that look at us, the upper. One
    that implodes has no shadow and is white; then it is sparks."""
    for c, tx, h, e in saucer_tiles(camx >> 8, camz >> 8, k, sd, boom):
        if e is not None and e >= IMP_T:
            yield from saucer_sparks(camx, camz, camh, k, c, tx, h, spin, e - IMP_T, q)
            continue
        ring, top, bottom, shadow = saucer_points(camx, camz, camh, k, c, tx, h, spin, e)
        if e is None:
            yield shadow[::-1], SAUCER_SHADOW[0], L.fogged(SAUCER_SHADOW[1], q)
        m = saucer_size(h)
        for apex, colours, first, second in ((bottom, SAUCER_BOT_COLOURS, 0, 1), (top, SAUCER_TOP_COLOURS, 1, 0)):
            if e is not None:
                colours = IMP_COLOURS
            for i in range(SAUCER_RING):
                p = [apex, ring[(i + first) % SAUCER_RING], ring[(i + second) % SAUCER_RING]]
                if OBJ.clockwise(*p, half=m > 1):     # (a big one, near: half the differences)
                    ramp, level = colours[i & 1]
                    yield p, ramp, L.fogged(level, q)


def saucer_probe(sd, spin, camx, camz, tx_, fx_, tz_, fz_, high):
    """The block (bx, bz) of the saucer a point is inside the box of, else None. The point: tile and
    place in it (1/32) along x and z, height in units (a byte). The box is 16 m to each side of the
    middle in x and z, 9 m up and down (m = the size); the tiles are compared as bytes. The first
    found is it, rows from the nearest."""
    for k in range(L.TILESZ):
        oz = ((camz >> 8) + k) & L.MASK
        for c, tx, h, _ in saucer_tiles(camx >> 8, camz >> 8, k, sd):
            m = saucer_size(h)
            alt = L.HMAP[oz][tx] + saucer_hover(h, spin)
            dy = (high - alt + 128 & 255) - 128
            dx, dz = (tx - tx_ + 1) & 255, (oz - tz_ + 1) & 255
            if dx < 3 and dz < 3 and abs((dx << 5) - 16 - fx_) <= 16 * m and abs((dz << 5) - 16 - fz_) <= 16 * m \
                    and abs(dy) <= SAUCER_REACH * m:
                return tx >> 3 & 63, oz >> 3 & 63, m
    return None


def saucer_floor(s):
    """The floor (units) over the craft when it is inside a saucer's box, else None."""
    camx, camz = F.cam_x(s), F.cam_z(s)
    v = ((camz & 255) * L.T >> 8) + F.SHIPREL
    h = s["alt"] >> 8 & 255
    hit = saucer_probe(s["sd"], s["spin"], camx, camz, camx >> 8 & 255, (camx & 255) >> 3, (camz >> 8) + (v >> 5) & 255, v & 31, h)
    return h + 1 if hit else None


F.EXTRA_FLOOR = saucer_floor


def pair(ramp, level):
    """The two colours of a level (0 .. 12) in a ramp; level 0 and the darkest fog are black."""
    colours = (BLACK,) + RAMPS[ramp]
    steps = 2 * (len(colours) - 1)                  # half steps are checkerboards
    q = (min(level, 12) * steps + 6) // 12
    return colours[q // 2], colours[(q + 1) // 2]


def corners(camx, camz, camh):
    """Screen x and y of the corners in hires pixels, row 0 nearest."""
    tx, tz = camx >> 8, camz >> 8
    fx, fz = (camx & 255) * L.T >> 8, (camz & 255) * L.T >> 8
    sx, sy = [], []
    for k in range(L.TILESZ + 1):
        r = L.RECIPZ[L.ZNEAR + k * L.T - fz]
        row = L.HMAP[(tz + k) & L.MASK]
        acc = CX * 128 - (L.TILESX // 2 * L.T + fx) * r
        for c in range(L.TILESX + 1):
            h = row[(tx - L.TILESX // 2 + c) & L.MASK]
            sx.append(acc >> 7)
            sy.append(CY + ((camh - h) * r >> 7))
            acc += L.T * r
    return sx, sy


def shadow(camx, camz, camh, cols):
    """The shadow's screen points and the tile row after which shadow and craft are drawn."""
    pts, near = [], 127
    for v in SH.SHADOW_VERTS:
        rx, _, rz = SH.rotate(cols, v)
        x, z8 = rx >> 1, rz >> 1
        r = SH.recip(z8)
        g = SH.ground(camx, camz, x, SH.SHIPZ + z8)
        off = abs(x * 2) * r >> 8                                   # as R.project, one bit more
        pts.append((CX + (-off if x < 0 else off), CY + ((camh - g) * r >> 7)))
        near = min(near, z8)
    fz = (camz & 255) * L.T >> 8
    return pts, (SH.SHIPZ - L.ZNEAR + near + fz) >> 5


def craft(cols, below, pull=0):
    """The visible faces of the craft as (points, ramp, level), in the model's order; imploding, its
    rotated points pulled towards its centre (halved pull times; a barrel's side by the whole depth)."""
    light = [R.dot3(cols[j], R.LIGHT) for j in range(3)]
    rb = min(below, SH.RBMAX)       # seen from no steeper than this: further down it only moves down
    down = (below * SH.R0 >> 7) - (rb * SH.R0 >> 7)
    pts, depth = [], []
    for v in SH.VERTS + BARRELS:
        rx, ry, rz = SH.rotate(cols, v)
        depth.append(rz)
        rx, ry, rz = rx >> pull, ry >> pull, rz >> pull
        r = SH.recip(rz >> 1)
        x = abs(rx) * r >> 8
        assert 0 <= 2 * rb + ry < 256
        pts.append((CX + (-x if rx < 0 else x), CY + ((2 * rb + ry) * r >> 8) + down))
    behind, before = [], []             # a barrel whose base is farther than the centre goes first
    for i in range(SH.NVERT, SH.NVERT + len(BARRELS), 2):
        (behind if depth[i] > 0 else before).append((barrel(pts[i], pts[i + 1]),) + BARREL_COLOUR)
    faces = []
    for ids, normal, fixed in SH.FACES:
        p = [pts[i] for i in ids]
        (ax, ay), (bx, by), (qx, qy) = p
        if (bx - ax) * (qy - ay) - (by - ay) * (qx - ax) > 0:
            if fixed:                                               # windows in front, nozzles behind
                faces.append((p, "glass", GLASS_LEVEL))
            else:
                faces.append((p, "craft", max(3, R.SHADE[R.dot3(normal, light) & 255])))
    return behind + faces + before


def barrel(base, tip):
    """A line two pixels thick from base to tip, as a quad running clockwise on screen."""
    (x0, y0), (x1, y1) = base, tip
    dx, dy = x1 - x0, y1 - y0
    if abs(dx) >= abs(dy):              # flat: thick downwards
        if dx >= 0:
            return [(x0, y0), (x1, y1), (x1, y1 + 2), (x0, y0 + 2)]
        return [(x1, y1), (x0, y0), (x0, y0 + 2), (x1, y1 + 2)]
    if dy > 0:                          # steep: thick to the right
        return [(x0, y0), (x0 + 2, y0), (x1 + 2, y1), (x1, y1)]
    return [(x1, y1), (x1 + 2, y1), (x0 + 2, y0), (x0, y0)]


def signed16(v):
    v &= 0xFFFF
    return v - 65536 if v >= 32768 else v


def ground_at(x, z):
    """Height of the ground at (x, z), tiles 8.8, between the four corners (32 steps a tile)."""
    ix, iz, fx, fz = x >> 8, z >> 8, (x & 255) >> 3, (z & 255) >> 3
    h = lambda a, b: L.HMAP[b & L.MASK][a & L.MASK]
    return SH._lerp(SH._lerp(h(ix, iz), h(ix + 1, iz), fx), SH._lerp(h(ix, iz + 1), h(ix + 1, iz + 1), fx), fz)


def shot_steps(s, joy):
    """One tick of the shots: move them, lose those that hit the ground or leave the tiles drawn,
    fire the next volley (s: the state after the craft has moved)."""
    camx, camz = F.cam_x(s), F.cam_z(s)
    mask = L.MAPN * 256 - 1
    shots = []
    for x, z, alt, vx, vz, vy, life in s["shots"]:
        if life:
            life -= 1
        if life:
            x, z, alt = (x + vx) & mask, (z + vz) & mask, (alt + vy) & 0xFFFF
            relx = signed16(x - camx) >> 3
            t = (signed16(z - camz) >> 3) + ((camz & 255) >> 3)
            if not (-SHOT_HALFW <= relx < SHOT_HALFW and 0 <= t < L.TILESZ * L.T) or ground_at(x, z) >= alt >> 8:
                life = 0
        shots.append((x, z, alt, vx, vz, vy, life) if life else SHOT_DEAD)
    sd = list(s["sd"])
    for i in reversed(range(SHOTS)):                    # the last first, as the 6502 does
        x, z, alt, _, _, _, life = shots[i]
        if life:
            hit = saucer_probe(tuple(sd), s["spin"], camx, camz, x >> 8 & 255, (x & 255) >> 3, z >> 8 & 255, (z & 255) >> 3, alt >> 8 & 255)
            if hit:
                idx = (hit[0] ^ hit[1]) & 7
                a, b = sd[idx]
                if not (b == hit[1] and a & 63 == hit[0]):
                    a, b = hit[0], hit[1]
                sd[idx] = (a + 64, b)
                if a + 64 >= 64 * SAUCER_HP:
                    s["score"] = (s["score"] + SAUCER_POINTS * (4 - hit[2])) & 0xFFFF     # 300, 200 or 100
                    s["boom"] = (BOOM_T, hit[0], hit[1])
                shots[i] = SHOT_DEAD
    s["sd"] = tuple(sd)
    cool = max(0, s["cool"] - 1)
    if joy & JOY_SHOT and cool == 0 and s["mode"] != F.CRASHED:
        cols = SH.matrix(s["yaw"], s["tilt"])
        nx, ny, nz = cols[2]                                    # the nose
        for tip in (BARRELS[1], BARRELS[3]):
            free = [i for i, shot in enumerate(shots) if not shot[6]]
            if not free:
                break
            rx, ry, rz = SH.rotate(cols, tip)
            vx = (nx >> 1) + (SIDE_STEP * s["vx"] >> 8)         # the craft's own speed goes along
            vz = (nz >> 1) + (SIDE_STEP * s["vz"] >> 8)
            assert -128 <= vx < 128 and -128 <= vz < 128
            shots[free[0]] = (((s["x"] >> 8) + rx * 4) & mask,
                              ((s["z"] >> 8) + SH.SHIPZ * 8 - L.ZNEAR * 8 + rz * 4) & mask,
                              (s["alt"] - ry * 128) & 0xFFFF, vx, vz, -ny * 16, SHOT_LIFE)
            cool = SHOT_COOL
    s["shots"], s["cool"] = tuple(shots), cool


def shot_dots(shots, camx, camz, camh):
    """(row of tiles, x, y) of the shots in sight."""
    out = []
    for x, z, alt, _, _, _, life in shots:
        if not life:
            continue
        relx = signed16(x - camx) >> 3
        relz = signed16(z - camz) >> 3
        r = L.RECIPZ[L.ZNEAR + relz]
        off = abs(relx) * r >> 7
        sx = CX + (-off if relx < 0 else off)
        dh = camh - (alt >> 8)
        if dh <= 0:
            continue
        sy = CY + (dh * r >> 7)
        if 0 <= sx <= W - 2 and GM.HUD_H <= sy <= H - 2:
            out.append(((relz + ((camz & 255) >> 3)) >> 5, sx, sy))
    return out


def particles(plume, below):
    """The live particles as quads; the fourth value marks them for the row's limit."""
    cy = CY + (below * SH.R0 >> 7)              # the craft's centre (craft() gives the same)
    for px, py, _, _, age in plume:
        if age:
            x, y = PL_OX + px, cy + PL_OY + (py >> 1)
            colour = PL_WHITE if age < 4 else PL_YELLOW if age < 8 else PL_DARK
            yield ([(x, y), (x + 2, y), (x + 2, y + 1), (x, y + 1)],) + colour + (True,)


def polygons(camx, camz, camh, yaw, tilt, below, plume=PL.EMPTY, visited=1, shots=NO_SHOTS, spin=0, crashed=None,
             sd=EMPTY_SD, boom=NO_BOOM):
    """Everything of a picture in drawing order: (points, ramp, level)."""
    sx, sy = corners(camx, camz, camh)
    cols = SH.matrix(yaw, tilt)
    shade, row = shadow(camx, camz, camh, cols)
    tx, tz = camx >> 8, camz >> 8
    fz = (camz & 255) * L.T >> 8
    n = L.TILESX + 1
    dots = shot_dots(shots, camx, camz, camh)
    painted = pad_in_view(camx, camz)
    if painted and painted[2] < row:                # the craft goes over the number
        row = painted[2]
    for k in range(L.TILESZ - 1, -1, -1):
        tiles = L.TMAP[(tz + k) & L.MASK]
        q = L.fog_step(k, fz)
        for c in L.COLUMNS:
            tile = tiles[(tx - L.TILESX // 2 + c) & L.MASK]
            fl = k * n + c
            ids = (fl, fl + n, fl + n + 1, fl + 1)
            for part in L.split(ids, sy):
                level = tile & 15
                if tile >> 4 == L.SEA:
                    level += SEA_UP - WAVE * ((tx + c + tz + k) & 1)    # (the parity of x ^ z)
                yield [(sx[i], sy[i]) for i in part], CLASS[tile >> 4], L.fogged(level, q)
            x, z = (tx - L.TILESX // 2 + c) & L.MASK, (tz + k) & L.MASK
            kind = OBJ.at(x, z, L.HMAP[z][x])
            if kind and k < OBJ.ROWS:                       # on its tile: the nearer ones cover it
                rf, rb = (L.RECIPZ[L.ZNEAR + j * L.T - fz] for j in (k, k + 1))
                for pts, ramp, level in OBJ.faces(kind, [(sx[i], sy[i]) for i in ids], rf, rb, k >= OBJ.FULL_ROWS):
                    yield pts, ramp, L.fogged(level, q)
        if painted and k == painted[2]:
            yield from pad_number(camx, camz, camh, visited, *painted)
        yield from saucers(camx, camz, camh, k, spin, q, sd, boom)
        for at, x, y in dots:                   # over their row's tiles, under the nearer ones
            if at == k:
                yield ([(x, y), (x + 2, y), (x + 2, y + 2), (x, y + 2)],) + SHOT_COLOUR + (True,)
        if k == row:
            for tri in ((0, 1, 2), (0, 2, 3)):
                yield [shade[i] for i in tri], "craft", 0
            yield from particles(plume, below)
            if crashed is None:                     # crashed (its age): it implodes, then sparks
                yield from craft(cols, below)
            elif crashed < IMP_T:
                yield from craft(cols, below, crashed >> 1)
            elif crashed < BOOM_T:
                yield from craft_sparks(crashed - IMP_T, below)


def start():
    """Standing on the pad with a full tank."""
    return {"x": F.STARTX << 8, "z": F.STARTZ << 8, "alt": F.STARTALT, "vx": 0, "vz": 0, "vy": 0,
            "yaw": 0, "tilt": 0, "mode": F.LANDED, "timer": 0, "fuel": F.FUEL_MAX, "score": 0, "armed": 0,
            "plume": PL.EMPTY, "rng": PL.SEED, "sd": EMPTY_SD, "pad": 0, "visited": 1, "lives": GM.LIVES, "score": 0,
            "bonus": GM.BONUS, "sub": 0, "win": 0, "emit": 0, "snd": SD.start(), "shots": NO_SHOTS, "cool": 0, "spin": 0,
            "boom": NO_BOOM,
            "target": next_target(craft_cell(F.STARTX & 0x3FFFF, F.STARTZ & 0x3FFFF), 1)}


def engine(s, joy):
    """One frame of the velocities and the position (lander_fly._engine with the sideways tuning)
    -> (particles to throw out, their speed down, their speed sideways)."""
    x1, _, z1 = SH.matrix(s["yaw"], s["tilt"])[1]       # the craft's "down"
    fire = joy & L.JOY_FIRE
    emit = vyb = exv = 0
    if s["fuel"] > 0:                           # an empty tank: no thrust at all
        burn = 0
        if fire or s["mode"] == F.FLYING:       # standing on the ground, tilting does not slide
            s["vx"] += (-x1 * F.THRUST_SIDE) >> 6
            s["vz"] += (-z1 * F.THRUST_SIDE) >> 6
            exv = x1 >> 4                       # the exhaust goes the other way than the push
            vyb = (-z1) >> 5                    # forward: towards the camera, which is down the screen
            if joy & 15:
                burn, emit = F.SIDE_BURN, F.EMIT_SIDE
        if fire:
            s["vy"] += F.THRUST_UP
            burn += F.FUEL_BURN
            emit, vyb = F.EMIT_HOVER, vyb + F.HOVER_VY
        s["fuel"] = max(0, s["fuel"] - burn)
    s["vy"] -= F.GRAVITY
    for k, sh in (("vx", SIDE_DRAGSH), ("vz", SIDE_DRAGSH), ("vy", F.DRAGSH)):
        assert -(128 << sh) <= s[k] < 128 << sh         # the 6502 takes v >> sh from one byte
        s[k] -= s[k] >> sh
    s["x"] = (s["x"] + SIDE_STEP * s["vx"]) & POS_MASK
    s["z"] = (s["z"] + SIDE_STEP * s["vz"]) & POS_MASK
    s["alt"] += s["vy"]
    if s["alt"] >= F.ALT_MAX * 256:
        s["alt"], s["vy"] = F.ALT_MAX * 256, 0
    assert s["alt"] >= 0
    return emit, vyb, exv


def next_target(cell, visited):
    """The nearest pad not visited yet, GM.NONE if there is none."""
    left = [(max(map(abs, towards(cell, p))), i) for i, p in enumerate(PADS) if not visited >> i & 1]
    return min(left)[1] if left else GM.NONE


def respawn(s):
    """Back on the pad last stood on, with a full tank; the game goes on."""
    fresh = start()
    for axis, k in (("x", 0), ("z", 1)):
        fresh[axis] = (fresh[axis] + ((PADS[s["pad"]][k] - PADS[0][k]) << 16)) & POS_MASK
    fresh["alt"] = (PADS[s["pad"]][2] + F.GEAR) * 256
    for k in ("pad", "visited", "lives", "score", "target", "win", "sub"):
        fresh[k] = s[k]
    return fresh


def arrive(s):
    """The craft stands on a pad."""
    cell = craft_cell(F.cam_x(s), F.cam_z(s))
    pad = nearest_pad(cell)
    s["pad"] = pad
    if s["visited"] >> pad & 1:
        return
    s["visited"] |= 1 << pad
    s["score"] = (s["score"] + 100 + (s["fuel"] >> 8) + s["bonus"]) & 0xFFFF
    s["bonus"] = GM.BONUS
    s["target"] = next_target(cell, s["visited"])
    if s["target"] == GM.NONE:
        s["win"] = GM.WIN_TICKS


def tick(state, joy):
    """One video frame of flying (ref/lander_fly.py fly_step without shots)."""
    s = dict(state)
    spin = (state["spin"] + 1) & 0xFFFF         # the saucers turn on, whatever else starts anew
    if s["boom"][0]:                            # a burst goes on
        s["boom"] = (s["boom"][0] - 1,) + tuple(s["boom"][1:])
    exhaust, fresh, burst = (0, 0, 0), False, False
    s["sub"] = (s["sub"] + 1) % GM.BONUS_TICKS
    if s["sub"] == 0 and s["bonus"]:
        s["bonus"] -= 1
    if s["win"]:
        s["win"] -= 1
        if s["win"] == 0:
            s, fresh = start(), True            # all nine were visited: a new game
    if fresh:
        pass
    elif s["mode"] == F.CRASHED:
        s["timer"] -= 1
        if s["timer"] == 0:
            s, fresh = respawn(s) if s["lives"] else start(), True
        else:
            s["yaw"] = (s["yaw"] + 16) & 255    # tumble
            if s["timer"] >= F.CRASH_FRAMES - 3:
                exhaust, burst = (EXPLODE_EMIT, 0, 0), True     # the first three ticks: an explosion
    else:
        F._steer(s, joy)
        exhaust = engine(s, joy)
    if not fresh:
        s["plume"], s["rng"] = PL.step(s["plume"], s["rng"], *exhaust, burst)
    s["spin"] = spin
    before = s["mode"]
    s["emit"] = exhaust[0]
    F._contact(s)
    if s["mode"] == F.CRASHED and before != F.CRASHED:
        s["lives"] -= 1
    if s["mode"] == F.LANDED:
        arrive(s)
    shot_steps(s, joy)
    return s


def advance(state, joy, ticks=TICKS):
    """The state after one picture with the joystick bits joy (1 = pressed). ticks: of the world in
    this picture (TICKS in PAL; NTSC's pictures come faster and get five sixths of a tick a frame)."""
    snd = state["snd"]
    for _ in range(ticks):
        state = tick(state, joy)
    height = (state["alt"] >> 8) - (F.floor_height(state) + F.GEAR)
    return dict(state, snd=SD.sound(snd, state, height))


def picture(state, stats=None):
    """The picture of a state."""
    camh, below = F.view(state)
    return render(F.cam_x(state), F.cam_z(state), camh, state["yaw"], state["tilt"], below=below, stats=stats,
                  plume=state["plume"], target=state["target"], visited=state["visited"], shots=state["shots"],
                  spin=state["spin"], sd=state["sd"],
                  crashed=F.CRASH_FRAMES - 1 - state["timer"] if state["mode"] == F.CRASHED and state["timer"] < F.CRASH_FRAMES
                  else None,
                  boom=state["boom"])


def hud_image(state):
    """The text around the picture: 24 lines of 320 colours, the first row's 8 over the picture, the others' 16 under it."""
    alt = GM.height(state["alt"] >> 8, F.ground_height(state) + F.GEAR)
    return GM.cells_image(GM.hud_cells(state["visited"], state["target"], state["lives"], state["score"],
                                       state["vx"], state["vz"], state["vy"], state["fuel"], alt))


def spans_of(pts):
    """(row, left, right) of a polygon as mega/tri.asm computes them: the vertices run clockwise on
    screen, edges going down bound it on the right, edges going up on the left, and an edge is walked
    from its top end with x in 1/128 pixel (x + 1/2 at the top row, the slope truncated toward zero)."""
    ys = [y for _, y in pts]
    top, bottom = max(GM.HUD_H, min(ys)), min(H, max(ys))
    if top >= bottom:
        return []
    left, right = [W] * H, [0] * H
    for i, (x0, y0) in enumerate(pts):
        x1, y1 = pts[(i + 1) % len(pts)]
        if y0 == y1:
            continue
        side = right if y1 > y0 else left
        if y0 > y1:
            x0, y0, x1, y1 = x1, y1, x0, y0
        slope = (abs(x1 - x0) << 7) // (y1 - y0)
        if x1 < x0:
            slope = -slope
        for y in range(max(y0, GM.HUD_H), min(y1, H)):
            side[y] = max(0, min(W, (x0 * 128 + 64 + slope * (y - y0)) >> 7))
    return [(y, left[y], right[y]) for y in range(top, bottom) if left[y] < right[y]]


def craft_cell(camx, camz):
    """The radar cell (8 x 8 tiles) under the craft."""
    fz = (camz & 255) * L.T >> 8
    tx, tz = camx >> 8, (camz >> 8) + ((fz + SH.SHIPZ - L.ZNEAR) >> 5)    # the tile under the craft
    return (tx & WD.MASK) // WD.K, (tz & WD.MASK) // WD.K


def towards(cell, pad):
    """The signed way in cells from cell to a pad, the short way round the world."""
    return tuple((p - c + WD.C // 2) % WD.C - WD.C // 2 for p, c in zip(WD.pad_cell(pad), cell))


def nearest_pad(cell, but=None):
    """The number of the nearest pad (the larger of the two distances), the first of equals."""
    return min((max(map(abs, towards(cell, p))), i) for i, p in enumerate(PADS) if i != but)[1]


def radar_colour(x, z):
    """The radar's colour of the cell at coarse point (x, z)."""
    if any(WD.pad_cell(p) == (x, z) for p in PADS):
        return RADAR_PAD
    h = lambda a, b: WD.COARSE[b % WD.C][a % WD.C]
    if not (h(x, z) or h(x + 1, z) or h(x, z + 1) or h(x + 1, z + 1)):
        return RADAR_SEA
    low = h(x, z)
    return RADAR_HIGH if low >= RADAR_HIGH_FROM else RADAR_MID if low >= RADAR_MID_FROM else RADAR_LOW


def radar(img, camx, camz, target=GM.NONE):
    cx, cz = craft_cell(camx, camz)
    for j in range(RADAR_D):
        for i in range(RADAR_W):
            img[RADAR_Y + j][RADAR_X + i] = radar_colour((cx - RADAR_W // 2 + i) % WD.C, (cz + RADAR_J - j) % WD.C)
    for row in img[RADAR_Y + RADAR_J - 1:RADAR_Y + RADAR_J + 2]:        # the craft: two bytes, three rows
        row[RADAR_X + RADAR_W // 2 - 2:RADAR_X + RADAR_W // 2 + 2] = [RADAR_MARK] * 4
    if target == GM.NONE:
        return
    way = towards((cx, cz), PADS[target])
    far = max(map(abs, way))
    # dots short of the pad, and one on the pad itself if the radar shows it
    for r in [r for r in RADAR_DOTS if far > r + 1] + ([far] if 2 < far <= RADAR_NEAR else []):
        x, z = ((abs(d) * r + far // 2) // far * (1 if d >= 0 else -1) for d in way)
        left, top = (RADAR_W // 2 + x) & ~1, RADAR_J - z
        for row in img[RADAR_Y + top:RADAR_Y + top + 2]:
            row[RADAR_X + left:RADAR_X + left + 2] = [RADAR_DOT] * 2


def render(camx, camz, camh=L.CAMH, yaw=0, tilt=0, below=SH.BELOW, stats=None, plume=PL.EMPTY, target=GM.NONE,
           visited=1, shots=NO_SHOTS, spin=0, crashed=None, sd=EMPTY_SD, boom=NO_BOOM):
    img = [[BLACK] * W for _ in range(H)]
    records = [0] * H
    for pts, ramp, level, *dot in list(polygons(camx, camz, camh, yaw, tilt, below, plume, visited, shots, spin, crashed, sd,
                                                boom)):
        colours = pair(ramp, level)
        spans = spans_of(pts)
        for y, left, right in spans:
            if records[y] >= (PL_ROOM if dot else SPANS):
                continue
            img[y][left:right] = [colours[(x + y) & 1] for x in range(left, right)]
            records[y] += 1
        if stats is not None:
            stats["polygons"] += 1
            stats["rows"] += len(spans)
            stats["bytes"] += sum(((b + 1) >> 1) - (a >> 1) for _, a, b in spans)
    if stats is not None:
        stats["records"] = max(records)
    radar(img, camx, camz, target)
    return img


# ------------------------------------------------------------ the number on a pad
def pad_in_view(camx, camz):
    """(pad, column, row) of the pad whose 3 x 3 tiles all lie in the view, or None."""
    tx, tz = camx >> 8, camz >> 8
    for i, (px, pz, _) in enumerate(PADS):
        c, k = (px - (tx - L.TILESX // 2)) & L.MASK, (pz - tz) & L.MASK
        if c <= L.TILESX - WD.PADN and k <= L.TILESZ - WD.PADN:
            return i, c, k
    return None


def pad_number(camx, camz, camh, visited, pad, c, k):
    """The polygons of the number painted on the pad that starts at view column c, row k."""
    fx, fz = (camx & 255) * L.T >> 8, (camz & 255) * L.T >> 8
    high = PADS[pad][2]
    ramp = "land" if visited >> pad & 1 else "roof"
    level = L.fogged(6, L.fog_step(k, fz))

    def point(x, z):
        r = L.RECIPZ[L.ZNEAR + k * L.T + z - fz]
        return (CX + (((c * L.T + x - L.TILESX // 2 * L.T - fx) * r) >> 7)), CY + ((camh - high) * r >> 7)

    for x0, x1, z0, z1 in GM.digit_rects(pad + 1):
        yield [point(x0, z0), point(x0, z1), point(x1, z1), point(x1, z0)], ramp, level


# VICE's "pepto" palette, for the preview only
PALETTE = [(0, 0, 0), (255, 255, 255), (104, 55, 43), (112, 164, 178), (111, 61, 134), (88, 141, 67),
           (53, 40, 121), (184, 199, 111), (111, 79, 37), (67, 57, 0), (154, 103, 89), (68, 68, 68),
           (108, 108, 108), (154, 210, 132), (108, 94, 181), (149, 149, 149)]


def write_png(path, images, scale=2):
    """The images one under another, a grey line between them."""
    lines = []
    for img in images:
        for row in img:
            line = b"".join(bytes(PALETTE[v]) * scale for v in row)
            lines += [line] * scale
        lines += [bytes((64, 64, 64)) * (W * scale)] * 4

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    raw = b"".join(b"\0" + line for line in lines)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W * scale, len(lines), 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    images = []
    for t, yaw, tilt in ((112, 0, 0), (40, 40, 16), (200, 200, 16)):
        images.append(render(*L.path(t), yaw=yaw, tilt=tilt))
    write_png(os.path.join(HERE, "ref_land.png"), images)
    worst = {}
    for t in range(0, 256, 2):
        stats = dict(polygons=0, rows=0, bytes=0, records=0)
        render(*L.path(t), yaw=t, tilt=16, stats=stats)
        for k, v in stats.items():
            worst[k] = max(worst.get(k, 0), v)
    print("worst of 128 frames of the path:", worst)


if __name__ == "__main__":
    main()


def H_buffer(img):
    """The bytes of the picture as mega/land.asm holds it: two pixels a byte, the left one low."""
    return [bytes(row[x] | row[x + 1] << 4 for x in range(0, W, 2)) for row in img]
