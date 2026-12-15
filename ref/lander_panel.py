"""The instrument panel of the flying build (stage 4): fuel, height above the ground,
horizontal and vertical speed, score. fly.asm / panel.asm must match it byte for byte.

It lives in the five character rows that the landscape does not draw (rows 20..24 of
the multicolor bitmap), so it needs no raster interrupt and is double buffered like the
rest. Text is a 3 x 5 pixel font in multicolor pixels (4 pixels per cell, one pixel
column left empty); every glyph is one cell, drawn only with pixel value %10, so its
colour is the low nibble of the cell's screen RAM and can change every frame.

    row 21:  FUEL [bar of 16 cells]  ALT hhh                 radar
    row 23:  HSP hhh  VSP ^vvv  SCORE sssss         (right eight cells, lander_radar.py)

HSP is the faster of the two horizontal speeds / 8, VSP the vertical one / 4; both
turn red when the craft is too fast to land. ALT is the height above the ground.
"""
import lander_fly as F
import lander_radar as RD

FIRST_CELL = 800                # the five rows start here (cell = row * 40 + column)
NCELLS = 200

GREEN, RED, WHITE, YELLOW, LGREY, DGREY = 5, 2, 1, 7, 15, 11
LABEL_BYTE = DGREY << 4 | LGREY
BAR_FILL = (21, 10)             # bar pixels from which it is green, yellow (else red)

FONT3X5 = {
    "0": (7, 5, 5, 5, 7), "1": (2, 6, 2, 2, 7), "2": (7, 1, 7, 4, 7), "3": (7, 1, 7, 1, 7),
    "4": (5, 5, 7, 1, 1), "5": (7, 4, 7, 1, 7), "6": (7, 4, 7, 5, 7), "7": (7, 1, 2, 2, 2),
    "8": (7, 5, 7, 5, 7), "9": (7, 5, 7, 1, 7),
    " ": (0, 0, 0, 0, 0), "^": (2, 7, 2, 2, 2), "v": (2, 2, 2, 7, 2),
    "F": (7, 4, 6, 4, 4), "U": (5, 5, 5, 5, 7), "E": (7, 4, 6, 4, 7), "L": (4, 4, 4, 4, 7),
    "A": (2, 5, 7, 5, 5), "T": (7, 2, 2, 2, 2), "H": (5, 5, 7, 5, 5), "S": (7, 4, 7, 1, 7),
    "P": (7, 5, 7, 4, 4), "V": (5, 5, 5, 5, 2), "C": (7, 4, 4, 4, 7), "O": (7, 5, 5, 5, 7),
    "R": (6, 5, 6, 5, 5),
}
GLYPH_CHARS = "0123456789 ^vFUELATHSPVCOR"      # glyph index = position in this string
BAR0 = len(GLYPH_CHARS)                         # glyphs BAR0 .. BAR0 + 4: bar cell with 0..4 pixels
BLANK, UP, DOWN = 10, 11, 12
NGLYPHS = BAR0 + 5
assert NGLYPHS * 8 < 256

# bar pixels: %10 filled, %01 track
BAR_BYTE = (0x55, 0x95, 0xA5, 0xA9, 0xAA)


def glyph_cell(index):
    """The eight bytes of a glyph's cell: lines 1 .. 5 hold the glyph."""
    if index >= BAR0:
        return [0] + [BAR_BYTE[index - BAR0]] * 5 + [0, 0]
    lines = [0]
    for rows in FONT3X5[GLYPH_CHARS[index]]:
        lines.append((rows >> 2 & 1) << 7 | (rows >> 1 & 1) << 5 | (rows & 1) << 3)
    return lines + [0, 0]


def glyph_table():
    return [b for i in range(NGLYPHS) for b in glyph_cell(i)]


# where everything stands (cell numbers)
FUEL_LABEL, BAR_CELL, BAR_CELLS = 841, 846, 16
ALT_LABEL, ALT_CELL = 863, 867
HSP_LABEL, HSP_CELL = 921, 925
VSP_LABEL, VSP_ARROW, VSP_CELL = 930, 934, 935
SCORE_LABEL, SCORE_CELL = 939, 945
LABELS = [(FUEL_LABEL, "FUEL"), (ALT_LABEL, "ALT"), (HSP_LABEL, "HSP"), (VSP_LABEL, "VSP"),
          (SCORE_LABEL, "SCORE")]


def static_labels():
    """(cell, glyph index) of the text that never changes."""
    return [(cell + i, GLYPH_CHARS.index(ch)) for cell, text in LABELS for i, ch in enumerate(text)]


def height_above_ground(s):
    return (s["alt"] >> 8) - (F.ground_height(s) + F.GEAR)


def panel(s):
    """(bytes of the five rows of the bitmap, screen RAM of their 200 cells)."""
    bitmap = bytearray(NCELLS * 8)
    screen = [0] * NCELLS

    def put(cell, glyph, colour):
        i = cell - FIRST_CELL
        bitmap[i * 8:i * 8 + 8] = bytes(glyph_cell(glyph))
        screen[i] = colour if colour == LABEL_BYTE else DGREY << 4 | colour

    def number(cell, value, digits, colour):
        assert 0 <= value < 10 ** digits, value
        for i, ch in enumerate(("%0*d" % (digits, value))):
            put(cell + i, int(ch), colour)

    for cell, glyph in static_labels():
        put(cell, glyph, LABEL_BYTE)
    fill = s["fuel"] >> 8
    colour = GREEN if fill >= BAR_FILL[0] else YELLOW if fill >= BAR_FILL[1] else RED
    for i in range(BAR_CELLS):
        put(BAR_CELL + i, BAR0 + max(0, min(4, fill - 4 * i)), colour)
    number(ALT_CELL, height_above_ground(s), 3, WHITE)
    fast = max(abs(s["vx"]), abs(s["vz"]))
    number(HSP_CELL, fast >> 3, 3, RED if fast > F.LAND_VH else GREEN)
    put(VSP_ARROW, UP if s["vy"] >= 0 else DOWN, RED if s["vy"] < -F.LAND_VY else GREEN)
    number(VSP_CELL, abs(s["vy"]) >> 2, 3, RED if s["vy"] < -F.LAND_VY else GREEN)
    number(SCORE_CELL, s["score"], 5, YELLOW)
    for k, cell in enumerate(RD.cells(s)):      # the radar: the right eight cells of every row
        i = k // 8 * 40 + RD.CELL_COL + k % 8
        bitmap[i * 8:i * 8 + 8] = bytes(cell)
        screen[i] = RD.SCREEN_BYTE
    return bytes(bitmap), screen


def paint(out, bitmap, screen):
    """Draw the panel into out, the 320 x 200 VIC colours of a screen (colour RAM is 0)."""
    for i in range(NCELLS):
        row, column = divmod(i, 40)
        for line in range(8):
            byte = bitmap[i * 8 + line]
            for p in range(4):
                v = byte >> (6 - 2 * p) & 3
                colour = (0, screen[i] >> 4, screen[i] & 15, RD.COLOUR if column >= RD.CELL_COL else 0)[v]
                y, x = 160 + row * 8 + line, column * 8 + p * 2
                out[y][x] = out[y][x + 1] = colour
