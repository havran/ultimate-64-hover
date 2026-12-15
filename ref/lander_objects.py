"""Reference for the objects on the ground (stage 5 of PLAN_LANDER.md): boxes and
pyramids standing on flat tiles. lander.asm / objects.asm must match it bit for bit.

An object stands on one tile. Its footprint is the tile shrunk to 7/8 about the
crossing of the diagonals (done on the projected corners, so there is no extra
perspective maths), its height is the world height times the 1/z of the corner's
tile row (vertical edges stay vertical on the screen, the camera does not rotate).
The object is drawn right after its tile, so everything that is further away is
behind it and the next rows are drawn over it, like the landscape.

Faces are drawn clockwise on screen; a face that points away draws nothing (the
filler takes the side of an edge from its direction). A box skips its left or right
face with one compare of the x of the near and far corner (the same result, for
less work); a pyramid leaves all three to the filler.

The map of objects is OMAP[z][x] = 0 (none), BOX or PYR, indexed like TMAP. Cell
colours: every face has the class of its object, so the cell of a box is red even
over green land.
"""
import lander as L
import raster as R
import scene as S

BOX, PYR = 1, 2
CLS_BOX, CLS_PYR = 3, 4                 # cell classes (the landscape has LAND, SEA, PAD)
HEIGHT = {BOX: 30, PYR: 44}             # world units; a tile is 32 wide
LEVEL_FRONT, LEVEL_TOP, LEVEL_LEFT, LEVEL_RIGHT = 6, 8, 7, 4
INSET = 4                               # diagonal >> INSET on each side: 7/8 of the tile
# both classes are brown (%01) and orange (%10): the land's brown is shared, so there are
# fewer colour clashes at the edges of an object
CELL = {CLS_BOX: L.BROWN << 4 | L.ORANGE, CLS_PYR: L.BROWN << 4 | L.ORANGE}
L.CELL.update(CELL)                     # cells() and wrong_pixels() know the new classes

# ---------------------------------------------------------------- the map
SPREAD = 6          # a tile is flat enough if its four corners differ by at most this
MIN_DIST = 3        # no two objects closer than this (tiles, max of |dx|, |dz|)
PAD_CLEAR = 4       # nothing this close to the pad (tiles)


def _spread(x, z):
    hs = [L.HMAP[z][x], L.HMAP[z][(x + 1) & L.MASK], L.HMAP[(z + 1) & L.MASK][x],
          L.HMAP[(z + 1) & L.MASK][(x + 1) & L.MASK]]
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
        omap[z][x] = BOX if (i >> 3) & 1 else PYR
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
    left), b2 (back right), b3 (front right), then the tops t0..t3 or the apex."""
    n = L.TILESX + 1
    fl = k * n + c
    fr, bl, br = fl + 1, fl + n, fl + n + 1
    h = HEIGHT[kind]
    out = {}
    for name, a, b, near in (("b0", fl, br, True), ("b2", br, fl, False)):
        out[name] = (sx[a] + ((sx[b] - sx[a]) >> INSET), sy[a] + ((sy[b] - sy[a]) >> INSET))
    for name, a, b in (("b1", bl, fr), ("b3", fr, bl)):
        out[name] = (sx[a] + ((sx[b] - sx[a]) >> INSET), sy[a] + ((sy[b] - sy[a]) >> INSET))
    hf, hb = h * rf >> 8, h * rb >> 8
    if kind == BOX:
        for i, hh in ((0, hf), (1, hb), (2, hb), (3, hf)):
            x, y = out["b%d" % i]
            out["t%d" % i] = (x, y - hh)
    else:
        ha = h * ((rf + rb) >> 1) >> 8
        out["a"] = ((out["b0"][0] + out["b2"][0]) >> 1, ((out["b0"][1] + out["b2"][1]) >> 1) - ha)
    return out


# faces in drawing order: (corner names, level, visibility test); "L" draws the face if
# b1.x < b0.x, "R" if b2.x > b3.x, None always. In the 6502 tables a point is a slot:
# b0..b3 = 0..3, t0..t3 = 4..7, the apex a = 4.
FACES = {BOX: [(("t0", "t3", "b3", "b0"), LEVEL_FRONT, None),
               (("t0", "t1", "t2", "t3"), LEVEL_TOP, None),
               (("t1", "t0", "b0", "b1"), LEVEL_LEFT, "L"),
               (("t3", "t2", "b2", "b3"), LEVEL_RIGHT, "R")],
         PYR: [(("b0", "a", "b3"), LEVEL_FRONT, None),
               (("b1", "a", "b0"), LEVEL_LEFT, None),
               (("b3", "a", "b2"), LEVEL_RIGHT, None)]}
CLASS = {BOX: CLS_BOX, PYR: CLS_PYR}
SLOT = {"b0": 0, "b1": 1, "b2": 2, "b3": 3, "t0": 4, "t1": 5, "t2": 6, "t3": 7, "a": 4}
NSLOTS = 8


def faces(p, kind):
    """(points, level, class) in drawing order."""
    out = []
    for names, level, test in FACES[kind]:
        if test == "L" and not p["b1"][0] < p["b0"][0]:
            continue
        if test == "R" and not p["b2"][0] > p["b3"][0]:
            continue
        out.append(([p[n] for n in names], level, CLASS[kind]))
    return out


SEEN = set()    # what the frames drawn so far covered (kind, fog step 16 or less, faces drawn)


def draw(img, owner, p, kind, q):
    """Draw the object into img; q is the fog step of its tile row."""
    fs = faces(p, kind)
    SEEN.add((kind, q < 16, len(fs), tuple(l for _, l, _ in fs)))
    for pts, level, cls in fs:
        owner[0] = cls
        S.draw_poly(img, pts, L.fogged(level, q), bottom=L.view_bottom())


def after_tile(camx, camz, sx, sy):
    """Hook for L.render_at(after_tile=...): draws the object of the tile just drawn."""
    tx, tz = camx >> 8, camz >> 8
    fz = (camz & 255) * L.T >> 8
    rr = row_recips(camz)

    def hook(k, c, img, owner):
        kind = OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK]
        if kind:
            draw(img, owner, points(sx, sy, k, c, rr[k], rr[k + 1], kind), kind, L.fog_step(k, fz))
    return hook


def visible(camx, camz):
    """Objects in view: (kind, k, c) for every tile of the window that has one."""
    tx, tz = camx >> 8, camz >> 8
    return [(OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK], k, c)
            for k in range(L.TILESZ) for c in range(L.TILESX)
            if OMAP[(tz + k) & L.MASK][(tx - L.TILESX // 2 + c) & L.MASK]]


if __name__ == "__main__":
    print("objects on the map:", count(), "boxes", sum(r.count(BOX) for r in OMAP),
          "pyramids", sum(r.count(PYR) for r in OMAP))
