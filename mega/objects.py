"""The objects on the landscape: trees, houses, towers and rocks. Spec for mega/draw.asm.

Where they stand is computed, not stored: the world is cut into blocks of 4 x 4 tiles, a hash of
the block says whether it holds an object, on which of its tiles and which kind; the height of the
ground picks the kinds that can be there. So there is at most one object in 16 tiles.

How they are drawn comes from ref/lander_objects.py: the footprint is the tile shrunk towards the
crossing of its diagonals, taken from the tile's projected corners, and the height is the world
height times the 1/z of the corner's row. Nothing but those two multiplies is new perspective.
"""
import world as WD

TREE, HOUSE, TOWER, ROCK = 1, 2, 3, 4
EMPTY = 0xC0                    # hash bits: the block is empty if both are set
PAD_CLEAR = 3                   # no object this close to a pad (tiles)
ROWS, FULL_ROWS = 10, 6         # rows of the view with objects; of those the ones with side faces
BANDS = (32, 64)                # ground lower than these: low, middle; else high
KINDS = ((TREE, TREE, HOUSE, TOWER),        # by the hash's bits 4 and 5, low ground
         (TREE, TREE, TREE, ROCK),          # middle
         (ROCK, ROCK, TREE, ROCK))          # high
# Every kind comes in three sizes, picked by the hash's bits 6 and 7 (never both set here). at()
# gives an object as 3 * kind - 2 + size (1 .. 12), 0 for none; SPEC is indexed by that.
# walls and roof: heights in the world's units (a tile is 32 wide); footprint shift (the corners
# move 1 / 2 ** shift of the diagonal inwards: 2 = half a tile wide, 3 = 3/4, 4 = 7/8); (ramp,
# level) of the front, left and right face of the walls and of the roof. With no walls the roof is
# the whole object, a pyramid.
def _shades(ramp, level):
    return ((ramp, level), (ramp, level + 2), (ramp, level - 2))


def _walls(ramp):
    return ((ramp, 12), (ramp, 9), (ramp, 6))


def _spec(wall, roof, shift, roofs, walls=None):
    return dict(wall=wall, roof=roof, shift=shift, walls=walls, roofs=roofs)


SIZES = {
    TREE: (_spec(0, 24, 2, _shades("land", 8)),             # a young one, light
           _spec(0, 42, 3, _shades("autumn", 8)),           # an orange one
           _spec(0, 60, 4, _shades("land", 4))),            # a tall dark fir
    HOUSE: (_spec(9, 9, 2, _shades("autumn", 8), _walls("pad")),        # a hut, orange roof
            _spec(16, 14, 3, _shades("sea", 6), _walls("craft")),       # a white house, blue roof
            _spec(20, 20, 4, _shades("roof", 6), _walls("autumn"))),    # a yellow hall, red roof
    TOWER: (_spec(30, 10, 2, _shades("roof", 6), _walls("pad")),
            _spec(46, 14, 2, _shades("violet", 7), _walls("pad")),
            _spec(62, 18, 3, _shades("autumn", 8), _walls("craft"))),
    ROCK: (_spec(0, 9, 3, _shades("pad", 5)),
           _spec(0, 18, 3, _shades("violet", 4)),
           _spec(0, 30, 4, _shades("pad", 4))),
}
SPEC = {3 * kind - 2 + size: spec for kind, sizes in SIZES.items() for size, spec in enumerate(sizes)}


def at(x, z, ground):
    """The object on the tile (x, z), 0 for none; ground = height of its near left corner."""
    bx, bz = x >> 2, z >> 2
    h = WD.NOISE[(WD.NOISE[bx] + bz) & 255]
    if h & EMPTY == EMPTY or (x & 3, z & 3) != (h & 3, h >> 2 & 3) or not ground:
        return 0
    for px, pz, _ in WD.PADS:
        if (x - px + PAD_CLEAR) & WD.MASK < WD.PADN + 2 * PAD_CLEAR and \
           (z - pz + PAD_CLEAR) & WD.MASK < WD.PADN + 2 * PAD_CLEAR:
            return 0
    band = 0 if ground < BANDS[0] else 1 if ground < BANDS[1] else 2
    return 3 * KINDS[band][h >> 4 & 3] - 2 + (h >> 6)


def height_at(kind, fx, fz, tile=32):
    """How far the object lifts the floor at (fx, fz) inside its tile."""
    if not kind:
        return 0
    m = tile >> SPEC[kind]["shift"]
    sp = SPEC[kind]
    return sp["wall"] + sp["roof"] if m <= fx <= tile - m and m <= fz <= tile - m else 0


TALL = 64                       # an apex this many pixels high: the turn test takes half the differences


def clockwise(p, q, s, half=False):
    """On the screen (y down). The 6502 multiplies one byte differences: of a tall object half of
    them, so that they fit."""
    d = q[0] - p[0], q[1] - p[1], s[0] - p[0], s[1] - p[1]
    if half:
        d = tuple(v >> 1 for v in d)
    assert all(-128 <= v <= 127 for v in d), d
    return d[0] * d[3] - d[1] * d[2] > 0


def faces(kind, corners, rf, rb, far=False):
    """[(points, ramp, level)] in drawing order. corners = screen points of the tile's front left,
    back left, back right and front right; rf, rb = 1/z of its front and back row. A far object
    shows only its front."""
    sp = SPEC[kind]
    sh = sp["shift"]
    fl, bl, br, fr = corners

    def towards(a, b):
        return a[0] + ((b[0] - a[0]) >> sh), a[1] + ((b[1] - a[1]) >> sh)

    b0, b1, b2, b3 = towards(fl, br), towards(bl, fr), towards(br, fl), towards(fr, bl)
    out = []
    if sp["wall"]:
        hf, hb = sp["wall"] * rf >> 7, sp["wall"] * rb >> 7
        t0, t1, t2, t3 = ((b[0], b[1] - d) for b, d in ((b0, hf), (b1, hb), (b2, hb), (b3, hf)))
        front, left, right = sp["walls"]
        out.append(([t0, t3, b3, b0],) + front)
        if b1[0] < b0[0] and not far:
            out.append(([t1, t0, b0, b1],) + left)
        if b2[0] > b3[0] and not far:
            out.append(([t3, t2, b2, b3],) + right)
        b0, b1, b2, b3 = t0, t1, t2, t3                     # the roof stands on the walls
    ha = sp["roof"] * ((rf + rb) >> 1) >> 7
    apex = (b0[0] + b2[0]) >> 1, ((b0[1] + b2[1]) >> 1) - ha
    for pts, colour in list(zip(([b0, apex, b3], [b1, apex, b0], [b3, apex, b2]), sp["roofs"]))[:1 if far else 3]:
        if clockwise(*pts, half=ha >= TALL):
            out.append((pts,) + colour)
    return out
