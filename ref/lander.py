"""Reference for the landscape measurement (step 1 of the hover game). lander.asm must
match it bit for bit.

An own design in the style of the classic hover-over-a-landscape games: a height map
seen by a camera with a FIXED orientation (it only moves), so there is no rotation:
every row of corners has one depth, 1/z is looked up once per row, x follows by
adding a constant step per column and y = height * 1/z by a quarter square multiply.
The horizon is not made by tilting the camera but by putting the centre of the
projection at the top of the screen (CY).

Tiles are drawn row by row from the back to the front (painter's algorithm), each
as one quad (step 2; step 1 drew two triangles, which differs in 5 pixels over the
256 frames of the 12 x 10 path, where a quad is not convex on screen). Within a row the outer tiles come first and the tile under the
camera last. The filler takes the side of an edge from its direction, so a triangle
that faces away on screen draws nothing (see backface_check()).

Shading is static (fixed light, fixed view direction), so the level and the class
(land, sea, pad) of every tile are computed once, in TMAP.
"""
import math

import raster as R
import scene as S

W, H = R.W, R.H

# ---------------------------------------------------------------- parameters
TILESX, TILESZ = 12, 10     # tiles across and in depth (corners: +1 each)
T = 32                      # tile edge in world units
MAPN = 64                   # height map MAPN x MAPN corners, wraps around
MASK = MAPN - 1
FOCAL = 97
ZNEAR = 128                 # depth of the nearest corner row at fraction 0
CAMH = 243                  # camera height above the sea
CX, CY = 80, -20            # centre of the projection: the horizon is above the screen
# Views tried (step 2): (CY, CAMH, TILESZ). "a" is step 1 (about 36 degrees below the
# horizon at the centre of the screen), "d" a lower camera (about 25 degrees) that
# sees further.
VIEWS = {"a": (-20, 243, 10), "d": (5, 170, 12)}

SEA_LEVEL, PAD_LEVEL = 2, 8
LAND, SEA, PAD = 0, 1, 2

# colours (VIC numbers): background black, %11 from color RAM for the whole screen
BLACK, WHITE, RED, CYAN, PURPLE, GREEN, BLUE, YELLOW = range(8)
ORANGE, BROWN, LRED, DGREY, GREY, LGREEN, LBLUE, LGREY = range(8, 16)
COLOR3 = LGREEN                         # color RAM, constant
# screen RAM per class: %01 colour << 4 | %10 colour
CELL = {LAND: BROWN << 4 | GREEN, SEA: BLUE << 4 | LBLUE, PAD: DGREY << 4 | GREY}

RECIPZ = [min(255, FOCAL * 256 // z) if z else 255 for z in range(768)]


# ---------------------------------------------------------------- map
def _raw_height(x, z):
    a = 2 * math.pi / MAPN
    return (26 * math.sin(a * (2 * x + z)) + 20 * math.sin(a * (x - 3 * z) + 1.0)
            + 12 * math.sin(a * (5 * x + 2 * z) + 2.0) + 7 * math.sin(a * (3 * x + 7 * z) + 0.5))


HOFFSET = 22
PADX, PADZ, PADN = 0, 0, 3      # set below from the path: pad tiles PADN x PADN


def path(t):
    """Camera (x, z) in frame t, tile units in 8.8."""
    camx = 32 * 256 + R.SIN[t & 255] * 12
    camz = 8 * 256 + t * 0x48
    return camx & 0xFFFF, camz & 0xFFFF


def _pad_origin():
    camx, camz = path(112)
    return ((camx >> 8) - 1) & MASK, ((camz >> 8) + 4) & MASK


PADX, PADZ = _pad_origin()


def _pad_tile(x, z):
    return (x - PADX) & MASK < PADN and (z - PADZ) & MASK < PADN


def _pad_corner(x, z):
    return (x - PADX) & MASK <= PADN and (z - PADZ) & MASK <= PADN


def _heights():
    hm = [[max(0, int(round(_raw_height(x, z) + HOFFSET))) for x in range(MAPN)] for z in range(MAPN)]
    pad_h = max(24, hm[(PADZ + 1) & MASK][(PADX + 1) & MASK])
    for z in range(MAPN):
        for x in range(MAPN):
            if _pad_corner(x, z):
                hm[z][x] = pad_h
    return hm, pad_h


HMAP, PADH = _heights()


def _clamp(v, lo, hi):
    return max(lo, min(hi, v))


def tile_level(x, z):
    """(class, level) of the tile whose front left corner is (x, z)."""
    hfl = HMAP[z][x]
    hfr = HMAP[z][(x + 1) & MASK]
    hbl = HMAP[(z + 1) & MASK][x]
    hbr = HMAP[(z + 1) & MASK][(x + 1) & MASK]
    if _pad_tile(x, z):
        return PAD, PAD_LEVEL
    if hfl == hfr == hbl == hbr == 0:
        return SEA, SEA_LEVEL
    # front edge rising to the right faces the light (from the left); higher is brighter
    return LAND, _clamp(6 + (hfr - hfl) // 3 + hfl // 16, 3, 12)


TMAP = [[(lambda c, l: c << 4 | l)(*tile_level(x, z)) for x in range(MAPN)] for z in range(MAPN)]


# ---------------------------------------------------------------- joystick camera
JOY_UP, JOY_DOWN, JOY_LEFT, JOY_RIGHT, JOY_FIRE = 1, 2, 4, 8, 16     # as on $dc00
ACCEL, DRAG, VMAX = 2, 1, 48            # velocity: tile units / 256 per frame
HSTEP, CAMH_MIN, CAMH_MAX = 2, 110, 230     # camera height; CAMH_MIN is above every hill
CAMX0, CAMZ0 = path(112)                # start: the pad in view


def camera_start():
    return {"x": CAMX0, "z": CAMZ0, "h": CAMH, "vx": 0, "vz": 0}


def _axis(v, neg, pos):
    if neg:
        return max(v - ACCEL, -VMAX)
    if pos:
        return min(v + ACCEL, VMAX)
    return v - DRAG if v > 0 else v + DRAG if v < 0 else 0


def camera_step(cam, joy):
    """Camera after one frame with the joystick bits joy (1 = pressed). With fire,
    up and down change the height and the flight forwards or backwards stops at once
    (no drifting while changing the height); else they fly forwards and backwards."""
    c = dict(cam)
    fire = bool(joy & JOY_FIRE)
    c["vx"] = _axis(c["vx"], joy & JOY_LEFT, joy & JOY_RIGHT)
    if fire and joy & JOY_UP:
        c["h"] = min(c["h"] + HSTEP, CAMH_MAX)
    elif fire and joy & JOY_DOWN:
        c["h"] = max(c["h"] - HSTEP, CAMH_MIN)
    c["vz"] = 0 if fire else _axis(c["vz"], joy & JOY_DOWN, joy & JOY_UP)
    c["x"] = (c["x"] + c["vx"]) & 0xFFFF
    c["z"] = (c["z"] + c["vz"]) & 0xFFFF
    return c


# ---------------------------------------------------------------- frame
def corners(camx, camz, camh=None):
    """Screen x and y of all (TILESX + 1) * (TILESZ + 1) corners, row 0 nearest."""
    camh = CAMH if camh is None else camh
    tx, tz = camx >> 8, camz >> 8
    fx, fz = (camx & 255) * T >> 8, (camz & 255) * T >> 8
    sx, sy = [], []
    for k in range(TILESZ + 1):
        r = RECIPZ[ZNEAR + k * T - fz]
        row = HMAP[(tz + k) & MASK]
        acc = CX * 256 - (TILESX // 2 * T + fx) * r
        for c in range(TILESX + 1):
            h = row[(tx - TILESX // 2 + c) & MASK]
            sx.append(acc >> 8)
            sy.append(CY + ((camh - h) * r >> 8))
            acc += T * r
    return sx, sy


COLUMNS = list(range(TILESX // 2)) + list(range(TILESX - 1, TILESX // 2 - 1, -1))


FOGROWS = 2      # the last rows fade in from black (0 = no fog)
CUTROWS = 0      # character rows at the bottom that are not drawn and shown black
                 # (hides the near edge of the grid; room for a panel later)


def view_bottom():
    """First logical row below the drawn view."""
    return H - 4 * CUTROWS


def fog_step(k, fz):
    """Fog step 0..15 of tile row k (0 nearest), 16 = none. The new far row appears at
    step 0 and brightens while the camera crosses two tiles, so a row does not pop in."""
    j = TILESZ - 1 - k
    if j >= FOGROWS:
        return 16
    return (j * T + fz) * 16 // (FOGROWS * T)


def fogged(level, q):
    return level if q == 16 else level * (q + 1) >> 4


def polygons(camx, camz, quads=True):
    """(corner ids, level, class) in drawing order: one quad per tile (front left,
    back left, back right, front right), or with quads=False two triangles."""
    tx, tz = camx >> 8, camz >> 8
    fz = (camz & 255) * T >> 8
    n = TILESX + 1
    for k in range(TILESZ - 1, -1, -1):
        row = TMAP[(tz + k) & MASK]
        q = fog_step(k, fz)
        for c in COLUMNS:
            tile = row[(tx - TILESX // 2 + c) & MASK]
            level = fogged(tile & 15, q)
            fl = k * n + c
            fr, bl, br = fl + 1, fl + n, fl + n + 1
            if quads:
                yield (fl, bl, br, fr), level, tile >> 4
            else:
                yield (fl, bl, br), level, tile >> 4
                yield (fl, br, fr), level, tile >> 4


class _Row(list):
    """An image row that also records which class wrote each pixel."""
    def __init__(self, owner):
        super().__init__([0] * W)
        self.owner = owner
        self.cls = [None] * W

    def __setitem__(self, x, v):
        super().__setitem__(x, v)
        self.cls[x] = self.owner[0]


def split(ids, sy):
    """A quad that is not monotone in y (back left and front right both strictly above
    or both strictly below front left and back right) would leave rows unfilled: the
    filler takes an edge's side from its direction. Draw it as two triangles."""
    if len(ids) == 4:
        fl, bl, br, fr = ids
        if (min(sy[bl], sy[fr]) > max(sy[fl], sy[br])) or (max(sy[bl], sy[fr]) < min(sy[fl], sy[br])):
            return [(fl, bl, br), (fl, br, fr)]
    return [ids]


def render(t, orient=False, quads=True):
    """render_at() for frame t of the fixed path."""
    return render_at(*path(t), orient=orient, quads=quads)


def render_at(camx, camz, camh=None, orient=False, quads=True, after_row=None, after_tile=None):
    """Logical image, class of every pixel (None = not drawn), polygons drawn.
    For a quad, V2 paints the cells after each part (split()), the bitmap is the same.

    orient=True also draws polygons that face away (vertex order reversed);
    quads=False draws two triangles per tile (step 1). after_tile(k, c, img, owner) is
    called after each tile (row k, 0 nearest, column c), after_row(k, img, owner) after
    each row."""
    sx, sy = corners(camx, camz, camh)
    owner = [None]
    img = [_Row(owner) for _ in range(H)]
    count = done = 0
    for ids, level, cls in polygons(camx, camz, quads):
        owner[0] = cls
        for part in split(ids, sy):
            pts = [(sx[i], sy[i]) for i in part]
            if orient:
                area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1]
                           for i in range(len(pts)))
                if area < 0:
                    pts.reverse()
            S.draw_poly(img, pts, level, bottom=view_bottom())
            count += 1
        if after_tile:
            after_tile(TILESZ - 1 - done // TILESX, COLUMNS[done % TILESX], img, owner)
        done += 1
        if after_row and done % TILESX == 0:     # a whole tile row is drawn
            after_row(TILESZ - done // TILESX, img, owner)
    return [list(r) for r in img], [r.cls for r in img], count


def cells(cls_img):
    """Screen RAM of the V2 build: the class that last wrote the centre pixel of each
    cell (logical pixel 4c+2, 4r+2), LAND where nothing did."""
    out = []
    for r in range(25):
        for c in range(40):
            k = cls_img[4 * r + 2][4 * c + 2]
            out.append(0 if r >= 25 - CUTROWS else CELL[LAND if k is None else k])
    return out


def colour_ram():
    """Colour %11 of every cell (constant): black in the cut rows."""
    return [0 if r >= 25 - CUTROWS else COLOR3 for r in range(25) for c in range(40)]


def wrong_pixels(img, cls_img, screen):
    """Pixels (colour %01 or %10) whose cell colour is not their own class's colour."""
    bad = total = 0
    for y in range(H):
        for x in range(W):
            v = img[y][x]
            if v in (1, 2):
                total += 1
                byte = screen[(y // 4) * 40 + x // 4]
                own = CELL[cls_img[y][x]]
                shift = 4 if v == 1 else 0
                if (byte >> shift) & 15 != (own >> shift) & 15:
                    bad += 1
    return bad, total


def colour_image(img, screen):
    """VIC colour of every logical pixel."""
    cram = colour_ram()
    return [[(BLACK, screen[(y // 4) * 40 + x // 4] >> 4, screen[(y // 4) * 40 + x // 4] & 15,
              cram[(y // 4) * 40 + x // 4])[img[y][x]]
             for x in range(W)] for y in range(H)]


def check_bounds(frames=256):
    """What the 6502 code relies on."""
    assert TILESX // 2 * T + T - 1 <= 255 and (TILESX + 1) * (TILESZ + 1) <= 256
    assert ZNEAR - T + 1 > 0 and ZNEAR + TILESZ * T < len(RECIPZ)
    assert max(max(r) for r in HMAP) <= CAMH and min(min(r) for r in HMAP) >= 0
    # joystick camera: CAMH - h stays in 0..255, velocity in a signed byte
    assert max(max(r) for r in HMAP) <= CAMH_MIN <= CAMH_MAX <= 255 - HSTEP
    assert 0 < ACCEL and 0 < DRAG and ACCEL + VMAX < 128
    for t in range(frames):
        sx, sy = corners(*path(t))
        assert all(-32768 <= x < 32768 for x in sx) and all(CY <= y < 256 + CY for y in sy)
