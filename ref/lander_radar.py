"""The radar (stage 4b): a window of the tile map around the craft, in the right eight
cells of the panel (8 x 5 cells = 64 x 40 screen pixels). North (far) is up; the camera
never turns, so the window never turns either. radar.asm must match it byte for byte.

One map tile is one multicolor pixel wide and two lines high, so a tile is square and the
window is 32 x 20 tiles. The window follows the craft in steps of four tiles sideways (one
cell, so the map is only copied) and tile by tile in depth; the craft's mark moves inside it.

Pixel values (the cell's screen RAM $65, colour RAM white):
    %01 sea (blue)   %10 land (green)   %11 the pad (white)   %00 high land (every other
    tile is black: dark green), and the marks: the craft (blinking black / white) and, when
    the pad is outside the window, a white dot on the window's edge towards it.
The map of the whole world is packed once (4 tiles a byte, 16 bytes a row) and lives at $b000.
"""
import lander as L
import lander_fly as F

COLS, ROWS = 32, 20             # window in tiles
CELL_COL = 32                   # first panel column of the radar
HILL = 9                        # land at this level or above is "high"
SEA, LAND, HIGH, PAD = 1, 2, 2, 3
SCREEN_BYTE = 6 << 4 | 5        # %01 blue, %10 green
COLOUR = 1                      # colour RAM of the radar cells: %11 white
PADCX, PADCZ = L.PADX + L.PADN // 2, L.PADZ + L.PADN // 2
CRAFT_J = 10                    # the craft's row in the window; row 0 is the farthest
PADK = (CRAFT_J - PADCZ) & 63
RBASE = 20 * 320 + CELL_COL * 8                  # bitmap offset of the radar's first cell


def tile_value(tx, tz):
    b = L.TMAP[tz][tx]
    cls, level = b >> 4, b & 15
    if cls == L.SEA:
        return SEA
    if cls == L.PAD:
        return PAD
    if level >= HILL and (tx + tz) & 1:
        return 0
    return LAND


def rmap():
    """64 rows of 16 bytes: the world, four tiles to a byte, the left one in the top bits."""
    out = []
    for tz in range(64):
        for k in range(16):
            v = [tile_value(4 * k + i, tz) for i in range(4)]
            out.append(v[0] << 6 | v[1] << 4 | v[2] << 2 | v[3])
    return out


RMAP = rmap()


def row_offsets():
    """Bitmap offset of the first line of each window row (two lines a row)."""
    return [RBASE + (j >> 2) * 320 + (j & 3) * 2 for j in range(ROWS)]


def cell_offsets():
    """Offsets of the 40 radar cells from the first one, in screen RAM / colour RAM."""
    return [cr * 40 + cc for cr in range(5) for cc in range(8)]


def cells(s):
    """The 40 radar cells (cr * 8 + cc), eight bytes each."""
    ctx, ctz = F.craft_tile(s)
    bx = ((ctx >> 2) - 4) & 15
    x0 = bx * 4
    rows = []
    for j in range(ROWS):
        row = RMAP[((ctz + CRAFT_J - j) & 63) * 16:][:16]
        vals = []
        for c in range(8):
            b = row[(bx + c) & 15]
            vals += [b >> 6 & 3, b >> 4 & 3, b >> 2 & 3, b & 3]
        rows.append(vals)
    ri, rj = (PADCX - x0) & 63, (ctz + PADK) & 63
    if ri >= 32 or rj >= ROWS:                  # the pad is outside the window: a dot on its edge
        i = ri if ri < 32 else (31 if ri < 48 else 0)
        j = rj if rj < ROWS else (19 if rj < 42 else 0)
        rows[j][i] = 3
    rows[CRAFT_J][(ctx - x0) & 63] = 3 if s["blink"] >> 3 & 1 else 0
    out = []
    for cr in range(5):
        for cc in range(8):
            cell = []
            for line in range(8):
                v = rows[cr * 4 + line // 2][cc * 4:cc * 4 + 4]
                cell.append(v[0] << 6 | v[1] << 4 | v[2] << 2 | v[3])
            out.append(cell)
    return out
