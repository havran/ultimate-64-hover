"""Reference for the objects on the ground (stage 5 of the Lander plan in docs/HISTORY.md): boxes, pyramids,
towers and trees standing on flat tiles. lander.asm / objects.asm must match it bit for bit.

An object stands on one tile. Its footprint is the tile shrunk about the crossing of the
diagonals (done on the projected corners, so there is no extra perspective maths), its
height is the world height times the 1/z of the corner's tile row (vertical edges stay
vertical on the screen, the camera does not rotate). The object is drawn right after its
tile, so everything further away is behind it and the next rows are drawn over it.

Four kinds, two shapes: a box shape (front, top, left and right face) and a pyramid shape
(apex above the middle; front, left and right face). Tower = a tall, narrow box,
tree = a narrow pyramid.

Faces are drawn clockwise on screen. A box skips its left or right face with one compare
of the x of the near and far corner; a pyramid skips a side face whose triangle is not
clockwise (cross product of 8 bit differences, two multiplies). The filler would draw
nothing for those faces anyway, the tests only save work.

Colour: objects change no cell colours. They are drawn in two global colours only, the
background (black) and colour RAM (light green), with a 2 x 2 ordered dither of 5 tones:
level 16 + k, k = 0 (all black) .. 4 (all green), see raster.dither(). The land keeps its
own cell colours, so there is no colour clash at the edges. Fog fades k to black like it
does for the land.

The map: OMAP[z][x] = 0 (none) or a kind, indexed like TMAP.
"""
import os

import lander as L
import raster as R
import scene as S

BOX, PYR, TOWER, TREE, TALL = 1, 2, 3, 4, 5
KINDS = (BOX, PYR, TOWER, TREE)         # the kinds the map is made of
ALL = KINDS + (TALL,)                   # TALL replaces some towers on low ground
# shape, world height (a tile is 32 wide), footprint shift (4: 7/8 of the tile, 2: 1/2) and
# the tone k (0..4) of each face
BOXSHAPE, PYRSHAPE = 0, 1
SPEC = {BOX: dict(shape=BOXSHAPE, height=30, inset=4, front=2, top=4, left=3, right=1),
        PYR: dict(shape=PYRSHAPE, height=44, inset=4, front=3, left=4, right=1),
        TOWER: dict(shape=BOXSHAPE, height=64, inset=2, front=1, top=3, left=2, right=0),
        TREE: dict(shape=PYRSHAPE, height=40, inset=2, front=2, left=3, right=1),
        TALL: dict(shape=BOXSHAPE, height=128, inset=2, front=1, top=3, left=2, right=0)}
ENABLED = os.environ.get("LANDER_OBJECTS", "1") != "0"      # as -D OBJECTS in lander.asm
TWO = R.TWO                             # levels from here on are the two colour dither


# ---------------------------------------------------------------- the map
SPREAD = 6          # a tile is flat enough if its four corners differ by at most this
MIN_DIST = 3        # no two objects closer than this (tiles, max of |dx|, |dz|)
PAD_CLEAR = 4       # nothing this close to the pad (tiles)
TALL_GROUND = 28    # a tower is twice as tall (TALL) on every second low tile: highest corner at most
                    # this, so ground + TALL height + the craft's GEAR stays under the ceiling


def _corners(x, z):
    return [L.HMAP[z][x], L.HMAP[z][(x + 1) & L.MASK], L.HMAP[(z + 1) & L.MASK][x],
            L.HMAP[(z + 1) & L.MASK][(x + 1) & L.MASK]]


def _spread(x, z):
    hs = _corners(x, z)
    return max(hs) - min(hs)


def _map(min_dist):
    """Deterministic placement: scan the map in a scrambled order, take every flat
    land tile that is far enough from the pad and from the objects taken so far."""
    omap = [[0] * L.MAPN for _ in range(L.MAPN)]
    order = sorted(range(L.MAPN * L.MAPN), key=lambda i: (i * 2654435761 >> 7) & 0xFFFF)
    for i in order:
        x, z = i & L.MASK, i >> 6
        if L.TMAP[z][x] >> 4 != L.LAND or _spread(x, z) > SPREAD:
            continue
        if (x - L.PADX + PAD_CLEAR) & L.MASK < L.PADN + 2 * PAD_CLEAR and \
           (z - L.PADZ + PAD_CLEAR) & L.MASK < L.PADN + 2 * PAD_CLEAR:
            continue
        if any(omap[(z + dz) & L.MASK][(x + dx) & L.MASK]
               for dz in range(-min_dist + 1, min_dist) for dx in range(-min_dist + 1, min_dist)):
            continue
        kind = KINDS[(i >> 3) & 3]
        if kind == TOWER and (i >> 5) & 1 and max(_corners(x, z)) <= TALL_GROUND:
            kind = TALL
        omap[z][x] = kind
    return omap


OMAP = _map(MIN_DIST)


def count():
    return sum(1 for row in OMAP for v in row if v)


# ---------------------------------------------------------------- one object
def row_recips(camz):
    fz = (camz & 255) * L.T >> 8
    return [L.RECIPZ[L.ZNEAR + k * L.T - fz] for k in range(L.TILESZ + 1)]


def points(sx, sy, k, c, rf, rb, kind):
    """Screen points of the object on tile (k, c): footprint b0 (front left), b1 (back
    left), b2 (back right), b3 (front right), then the tops t0..t3 or the apex a."""
    n = L.TILESX + 1
    fl = k * n + c
    fr, bl, br = fl + 1, fl + n, fl + n + 1
    sp = SPEC[kind]
    h, sh = sp["height"], sp["inset"]
    out = {}
    for name, a, b in (("b0", fl, br), ("b2", br, fl), ("b1", bl, fr), ("b3", fr, bl)):
        out[name] = (sx[a] + ((sx[b] - sx[a]) >> sh), sy[a] + ((sy[b] - sy[a]) >> sh))
    hf, hb = h * rf >> 8, h * rb >> 8
    if sp["shape"] == BOXSHAPE:
        for i, hh in ((0, hf), (1, hb), (2, hb), (3, hf)):
            x, y = out["b%d" % i]
            out["t%d" % i] = (x, y - hh)
    else:
        ha = h * ((rf + rb) >> 1) >> 8
        out["a"] = ((out["b0"][0] + out["b2"][0]) >> 1, ((out["b0"][1] + out["b2"][1]) >> 1) - ha)
    return out


# faces in drawing order: (corner names, which tone of SPEC, visibility test). Tests: "L"
# draws a box face if b1.x < b0.x, "R" if b2.x > b3.x; "C" draws a pyramid face if its first
# three points are clockwise; None always. In the 6502 tables a point is a slot:
# b0..b3 = 0..3, t0..t3 = 4..7, the apex a = 4.
FACES = {BOXSHAPE: [(("t0", "t3", "b3", "b0"), "front", None),
                    (("t0", "t1", "t2", "t3"), "top", None),
                    (("t1", "t0", "b0", "b1"), "left", "L"),
                    (("t3", "t2", "b2", "b3"), "right", "R")],
         PYRSHAPE: [(("b0", "a", "b3"), "front", None),
                    (("b1", "a", "b0"), "left", "C"),
                    (("b3", "a", "b2"), "right", "C")]}
SLOT = {"b0": 0, "b1": 1, "b2": 2, "b3": 3, "t0": 4, "t1": 5, "t2": 6, "t3": 7, "a": 4}
NSLOTS = 8
TESTS = {None: 0, "L": 1, "R": 2, "C": 3}


def cross(p0, p1, p2):
    """> 0 if p0, p1, p2 run clockwise on the screen (y down). The 6502 subtracts the low
    bytes, so every difference must fit a signed byte."""
    d = (p1[0] - p0[0], p1[1] - p0[1], p2[0] - p0[0], p2[1] - p0[1])
    assert all(-127 <= v <= 127 for v in d), d
    return d[0] * d[3] - d[2] * d[1]


def faces(p, kind):
    """(points, tone) in drawing order."""
    sp = SPEC[kind]
    out = []
    for names, tone, test in FACES[sp["shape"]]:
        pts = [p[n] for n in names]
        if test == "L" and not p["b1"][0] < p["b0"][0]:
            continue
        if test == "R" and not p["b2"][0] > p["b3"][0]:
            continue
        if test == "C" and not cross(*pts[:3]) > 0:
            continue
        out.append((pts, sp[tone]))
    return out


SEEN = set()    # what the frames drawn so far covered (kind, in the fog, tones of the faces drawn)


def draw(img, p, kind, q):
    """Draw the object into img; q is the fog step of its tile row. The cell classes of the
    pixels stay as they are."""
    fs = faces(p, kind)
    SEEN.add((kind, q < 16, tuple(t for _, t in fs)))
    keep = [list(r.cls) for r in img]
    for pts, tone in fs:
        S.draw_poly(img, pts, TWO + L.fogged(tone, q), bottom=L.view_bottom())
    for r, cls in zip(img, keep):
        r.cls[:] = cls


def after_tile(camx, camz, sx, sy):
    """Hook for L.render_at(after_tile=...): draws the object of the tile just drawn."""
    tx, tz = camx >> 8, camz >> 8
    fz = (camz & 255) * L.T >> 8
    rr = row_recips(camz)

    def hook(k, c, img, owner):
        kind = OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK]
        if kind:
            draw(img, points(sx, sy, k, c, rr[k], rr[k + 1], kind), kind, L.fog_step(k, fz))
    return hook


def visible(camx, camz):
    """Objects in view: (kind, k, c) for every tile of the window that has one."""
    tx, tz = camx >> 8, camz >> 8
    return [(OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK], k, c)
            for k in range(L.TILESZ) for c in range(L.TILESX)
            if OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK]]


# ---------------------------------------------------------------- the craft hits an object
def margin(kind):
    """The footprint of the object, as a margin to each edge of its tile (world units; tile 32)."""
    return L.T >> SPEC[kind]["inset"]


def height_at(tx, tz, fx, fz):
    """How far the object on tile (tx, tz) lifts the floor at (fx, fz) in the tile, 0 if the
    point is outside the footprint or there is no object. The craft crashes into the object when
    it touches that floor, so a soft landing on a roof does not happen (not over a pad)."""
    kind = OMAP[tz][tx]
    if kind:
        m = margin(kind)
        if m <= fx <= L.T - m and m <= fz <= L.T - m:
            return SPEC[kind]["height"]
    return 0


if __name__ == "__main__":
    print("objects on the map:", count(), {k: sum(r.count(k) for r in OMAP) for k in ALL})
