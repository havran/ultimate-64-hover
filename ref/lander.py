"""Reference for the landscape measurement (step 1 of the hover game). lander.asm must
match it bit for bit.

An own design in the style of the classic hover-over-a-landscape games: a height map
seen by a camera with a FIXED orientation (it only moves), so there is no rotation:
every row of corners has one depth, 1/z is looked up once per row, x follows by
adding a constant step per column and y = height * 1/z by a quarter square multiply.
The horizon is not made by tilting the camera but by putting the centre of the
projection at the top of the screen (CY).

Tiles are drawn row by row from the back to the front (painter's algorithm), each
as two triangles. Within a row the outer tiles come first and the tile under the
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

SEA_LEVEL, PAD_LEVEL = 2, 8
LAND, SEA, PAD = 0, 1, 2

# colours (VIC numbers): background black, %11 from color RAM for the whole screen
BLACK, WHITE, RED, CYAN, PURPLE, GREEN, BLUE, YELLOW = range(8)
ORANGE, BROWN, LRED, DGREY, GREY, LGREEN, LBLUE, LGREY = range(8, 16)
COLOR3 = LGREEN                         # color RAM, constant
# screen RAM per class: %01 colour << 4 | %10 colour
CELL = {LAND: BROWN << 4 | GREEN, SEA: BLUE << 4 | LBLUE, PAD: DGREY << 4 | GREY}

RECIPZ = [min(255, FOCAL * 256 // z) if z else 255 for z in range(512)]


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


# ---------------------------------------------------------------- frame
def corners(camx, camz):
    """Screen x and y of all (TILESX + 1) * (TILESZ + 1) corners, row 0 nearest."""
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
            sy.append(CY + ((CAMH - h) * r >> 8))
            acc += T * r
    return sx, sy


COLUMNS = list(range(TILESX // 2)) + list(range(TILESX - 1, TILESX // 2 - 1, -1))


def triangles(camx, camz):
    """(corner ids, level, class) in drawing order."""
    tx, tz = camx >> 8, camz >> 8
    n = TILESX + 1
    for k in range(TILESZ - 1, -1, -1):
        row = TMAP[(tz + k) & MASK]
        for c in COLUMNS:
            tile = row[(tx - TILESX // 2 + c) & MASK]
            fl = k * n + c
            fr, bl, br = fl + 1, fl + n, fl + n + 1
            yield (fl, bl, br), tile & 15, tile >> 4
            yield (fl, br, fr), tile & 15, tile >> 4


class _Row(list):
    """An image row that also records which class wrote each pixel."""
    def __init__(self, owner):
        super().__init__([0] * W)
        self.owner = owner
        self.cls = [None] * W

    def __setitem__(self, x, v):
        super().__setitem__(x, v)
        self.cls[x] = self.owner[0]


def render(t, orient=False):
    """Logical image, class of every pixel (None = not drawn), triangles drawn.

    orient=True also draws triangles that face away (vertex order reversed)."""
    camx, camz = path(t)
    sx, sy = corners(camx, camz)
    owner = [None]
    img = [_Row(owner) for _ in range(H)]
    count = 0
    for ids, level, cls in triangles(camx, camz):
        pts = [(sx[i], sy[i]) for i in ids]
        if orient:
            (x0, y0), (x1, y1), (x2, y2) = pts
            if (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0) < 0:
                pts.reverse()
        owner[0] = cls
        S.draw_poly(img, pts, level)
        count += 1
    return [list(r) for r in img], [r.cls for r in img], count


def cells(cls_img):
    """Screen RAM of the V2 build: the class that last wrote the centre pixel of each
    cell (logical pixel 4c+2, 4r+2), LAND where nothing did."""
    out = []
    for r in range(25):
        for c in range(40):
            k = cls_img[4 * r + 2][4 * c + 2]
            out.append(CELL[LAND if k is None else k])
    return out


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
    return [[(BLACK, screen[(y // 4) * 40 + x // 4] >> 4, screen[(y // 4) * 40 + x // 4] & 15, COLOR3)[img[y][x]]
             for x in range(W)] for y in range(H)]


def check_bounds(frames=256):
    """What the 6502 code relies on."""
    assert TILESX // 2 * T + T - 1 <= 255 and (TILESX + 1) * (TILESZ + 1) <= 256
    assert ZNEAR - T + 1 > 0 and ZNEAR + TILESZ * T < len(RECIPZ)
    assert max(max(r) for r in HMAP) <= CAMH and min(min(r) for r in HMAP) >= 0
    for t in range(frames):
        sx, sy = corners(*path(t))
        assert all(-32768 <= x < 32768 for x in sx) and all(CY <= y < 256 + CY for y in sy)
