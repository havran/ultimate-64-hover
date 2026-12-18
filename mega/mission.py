"""The game on the landscape: visit all nine pads. Spec for mega/mission.asm.

The craft starts on pad 1. The radar's dots point to the target, the nearest pad not visited yet.
A landing on a pad not visited lights its number and scores 100 + the fuel left (0 .. 64) + a bonus
that falls with the time since the last new pad. A crash costs one of three lives and puts the craft
back on the pad it last stood on; with no life left, and a while after the ninth pad, a new game
starts.

The text over the picture (one row) and under it (two rows) is the VIC's text in the game's own
characters, every symbol one hires 8 x 8 character (see hud_cells):
    ships   PLATFORMS 123456789   SCORE 00000
    FUEL [gauge, 35 cells, to the right edge]
    ALT 000   HSP 040   VSP ^015
the craft left (two characters each, the halves in two colours), the nine numbers (red = not
visited, green = visited, white = the target), the score; the gauge is green, yellow under half a
tank, red under a quarter; ALT is the height over the ground under the craft (the terrain, not
the objects on it), green high up, yellow from ALT_YELLOW, red from ALT_RED down to 0; the sideways
speed and the speed up or down are green while the craft may land with them, red when that would
break it. Each pad also has its number painted on it.
"""
import json
import os

import lander_fly as F
HUD_H = 12                      # the landscape's top rows: nothing reaches them, so the game neither
                                # shows them nor keeps a buffer for them (the canvas starts under)
LIVES = 3
BONUS, BONUS_TICKS = 200, 8     # the bonus falls by one every so many ticks
WIN_TICKS = 250                 # this long after the ninth pad a new game starts
NONE = 255                      # no target

BLACK, WHITE, RED, GREEN, YELLOW, DGREY = 0, 1, 2, 5, 7, 11
CYAN = 3                    # the craft icons' right halves: hires colours are 0 .. 7 (light blue, 14, is multicolour)
MC_DARK, MC_LIT, MC_BIT = 1, 3, 8      # the gauge's multicolour: $d022 is DGREY; colour RAM 8 and up is multicolour
HALF_HI, QUARTER_HI = F.FUEL_MAX >> 9, F.FUEL_MAX >> 10   # fuel >> 8 under these: yellow, red

# the text around the picture: three rows of 40 cells (one over the picture, two under it), each
# cell one hires 8 x 8 character in its colour (0 .. 15) on black. Cell numbers count from the
# first row's first cell.
TEXT_W, TEXT_ROWS = 40, 3
BLANK = (0,) * 8
ROW1, ROW2 = TEXT_W, 2 * TEXT_W
LIFE_COL, SQUARE_COL, SCORE_COL, SCORE_DIGITS = 0, 17, 35, 5      # the first row: the squares side by side
BAR_COL, BAR_CELLS = ROW1 + 5, 35                                  # the second row: FUEL and the gauge
ALT_COL = ROW2 + 4                                                 # the third row: ALT 000   HSP 000   VSP ^000
SIDE_COL = ROW2 + 14
VERT_COL = ROW2 + 24                                               # (the arrow; its digits follow)
ALT_YELLOW, ALT_RED = 48, 16                                       # ALT under these: yellow, red
# the words that never change: (first cell, text)
WORDS = ((7, "PLATFORMS"), (29, "SCORE"), (ROW1, "FUEL"), (ROW2, "ALT"), (ROW2 + 10, "HSP"), (ROW2 + 20, "VSP"))
# 3 x 5 digits, rows from the top, bit 2 the left column
FONT = (0o75557, 0o26227, 0o71747, 0o71717, 0o55711, 0o74717, 0o74757, 0o71111, 0o75757, 0o75717,
        0o27222, 0o22272)                       # 10, 11: up, down
UP_GLYPH, DOWN_GLYPH = 10, 11
# the text's glyphs: 0 .. 9, up, down. 5 x 5 pixels, in columns 1 .. 5 and lines 2 .. 6 of the cell: the
# letters (6 lines high from line 1) are centred in the cell, the digits stand on the same baseline
_G5 = ((".###.", "#...#", "#...#", "#...#", ".###."),
       ("..#..", ".##..", "..#..", "..#..", ".###."),
       (".###.", "#...#", "..##.", ".#...", "#####"),
       ("####.", "....#", ".###.", "....#", "####."),
       ("...#.", "..##.", ".#.#.", "#####", "...#."),
       ("#####", "#....", "####.", "....#", "####."),
       (".###.", "#....", "####.", "#...#", ".###."),
       ("#####", "....#", "...#.", "..#..", "..#.."),
       (".###.", "#...#", ".###.", "#...#", ".###."),
       (".###.", "#...#", ".####", "....#", ".###."),
       ("..#..", ".###.", "#.#.#", "..#..", "..#.."),
       ("..#..", "..#..", "#.#.#", ".###.", "..#.."))
GLYPHS = tuple(("........", "........") + tuple("." + line + ".." for line in g) + ("........",)
               for g in _G5)
# the left half of a spare ship; the right one is its mirror, in another colour
SHIP = (".......#", "......##", ".....###", "....####", "...#####", "..######", ".###.###", ".#....##")
# the letters of the words, six lines high. F U E L were the gauge's label from line 1 on and are redrawn
# in X64 IDE (mega/chars_edit.json) one line lower; the others are drawn there at once, from line 2 on.
LETTER_NAMES = "FUELPATORMSCHV"
LETTERS = (("######..", "##......", "#####...", "##......", "##......", "##......"),     # F
           ("##..##..", "##..##..", "##..##..", "##..##..", "##..##..", ".####..."),     # U
           ("######..", "##......", "#####...", "##......", "##......", "######.."),     # E
           ("##......", "##......", "##......", "##......", "##......", "######.."),     # L
           ("#####...", "##..##..", "##..##..", "#####...", "##......", "##......"),     # P
           (".####...", "##..##..", "##..##..", "######..", "##..##..", "##..##.."),     # A
           ("######..", "..##....", "..##....", "..##....", "..##....", "..##...."),     # T
           (".####...", "##..##..", "##..##..", "##..##..", "##..##..", ".####..."),     # O
           ("#####...", "##..##..", "##..##..", "#####...", "##.##...", "##..##.."),     # R
           ("##..##..", "######..", "######..", "##..##..", "##..##..", "##..##.."),     # M
           (".#####..", "##......", ".####...", "....##..", "....##..", "#####..."),     # S
           (".####...", "##..##..", "##......", "##......", "##..##..", ".####..."),     # C
           ("##..##..", "##..##..", "##..##..", "######..", "##..##..", "##..##.."),     # H
           ("##..##..", "##..##..", "##..##..", "##..##..", ".####...", "..##...."))     # V
OLD_LETTERS = 4                 # the first four have the older, higher place


def glyph_row(digit, row):
    """The three columns of a digit's row, left first."""
    bits = FONT[digit] >> (3 * (4 - row))
    return [bits >> 2 & 1, bits >> 1 & 1, bits & 1]


def hires_char(lines):
    """8 lines of 8 pixels ('#' set) as a character's bytes."""
    return tuple(sum(0x80 >> x for x, ch in enumerate(line) if ch == "#") for line in lines)


def digit_char(glyph):
    return hires_char(GLYPHS[glyph])


def ship_chars():
    return hires_char(SHIP), hires_char([line[::-1] for line in SHIP])


def square_char(number):
    """A pad's number: a filled square with the digit left out."""
    grid = [["."] + ["#"] * 7 for _ in range(7)] + [["."] * 8]
    for row in range(5):
        for x, on in enumerate(glyph_row(number, row)):
            if on:
                grid[1 + row][3 + x] = "."
    return hires_char(["".join(line) for line in grid])


def letter_char(i):
    pad = ("." * 8,)
    return hires_char(pad + LETTERS[i] + pad if i < OLD_LETTERS else pad + pad + LETTERS[i])


def letter(name):
    return letter_char(LETTER_NAMES.index(name))


def bar_char(part):
    """A cell of the gauge in multicolour (colour RAM 8 and up): 0 .. 4 of its four double pixels lit
    (bits 11: the cell's colour), the others dark grey (bits 01: $d022)."""
    line = sum(MC_LIT << 6 - 2 * k if k < part else MC_DARK << 6 - 2 * k for k in range(4))
    return (0,) + (line,) * 6 + (0,)


# characters redrawn in X64 IDE (mega/ide_import.py): {the bytes generated here: the drawn ones}.
# A character keeps its place everywhere; only what it shows changes.
EDITS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "chars_edit.json")
DRAWN = {}
if os.path.exists(EDITS):
    with open(EDITS, encoding="utf-8") as _f:
        DRAWN = {tuple(old): tuple(new) for old, new in json.load(_f)}


def drawn(char):
    return DRAWN.get(char, char)


def all_chars():
    """Every character the text can show."""
    out = {BLANK}
    out.update(digit_char(d) for d in range(len(GLYPHS)))
    out.update(ship_chars())
    out.update(square_char(n) for n in range(1, 10))
    out.update(letter_char(i) for i in range(len(LETTERS)))
    out.update(bar_char(k) for k in range(0, 5))
    return out


def speeds(vx, vz, vy):
    """[(glyph, cell, colour)] of the two speeds."""
    side = max(abs(vx), abs(vz))
    across = RED if side > F.LAND_VH else GREEN
    down = RED if vy < -F.LAND_VY else GREEN
    out = [(UP_GLYPH if vy >= 0 else DOWN_GLYPH, VERT_COL, down)]
    for value, col, colour in ((side >> 3, SIDE_COL, across), (abs(vy) >> 2, VERT_COL + 1, down)):
        assert value < 1000
        out += [(value // 10 ** (2 - i) % 10, col + i, colour) for i in range(3)]
    return out


def gauge_cells(fuel):
    """The gauge's quarter cells lit: 0 .. 140 (fuel >> 7, its 16th and half of that again, rounded up;
    a last drop shows)."""
    units = fuel >> 7
    sixteenth = units >> 4
    return units + sixteenth + (sixteenth + 1 >> 1) or int(fuel > 0)


def height(alt, ground):
    """ALT: the craft's height over the ground (alt and ground are tiles' heights: alt >> 8, and the ground
    under the craft with the gear's height), 0 when it stands."""
    return max(0, alt - ground)


def alt_colour(alt):
    return GREEN if alt >= ALT_YELLOW else YELLOW if alt >= ALT_RED else RED


def hud_cells(visited, target, lives, score, vx=0, vz=0, vy=0, fuel=F.FUEL_MAX, alt=0):
    """[(character, colour RAM)] of the three text rows. alt: the height over the ground (see height)."""
    cells = [(BLANK, WHITE)] * (TEXT_W * TEXT_ROWS)
    left, right = ship_chars()
    for i in range(lives):
        cells[LIFE_COL + 2 * i] = (left, WHITE)
        cells[LIFE_COL + 2 * i + 1] = (right, CYAN)
    for at, word in WORDS:
        for i, name in enumerate(word):
            cells[at + i] = (letter(name), WHITE)
    for n in range(9):
        fill = WHITE if n == target else GREEN if visited >> n & 1 else RED
        cells[SQUARE_COL + n] = (square_char(n + 1), fill)
    glyphs = [(score // 10 ** (SCORE_DIGITS - 1 - i) % 10, SCORE_COL + i, WHITE) for i in range(SCORE_DIGITS)]
    glyphs += [(alt // 10 ** (2 - i) % 10, ALT_COL + i, alt_colour(alt)) for i in range(3)]
    for glyph, col, colour in glyphs + speeds(vx, vz, vy):
        cells[col] = (digit_char(glyph), colour)
    lit = gauge_cells(fuel)
    high = fuel >> 8
    full = GREEN if high >= HALF_HI else YELLOW if high >= QUARTER_HI else RED
    for i in range(BAR_CELLS):
        part = max(0, min(4, lit - 4 * i))
        cells[BAR_COL + i] = (bar_char(part), full | MC_BIT if part else DGREY)
    return cells


def cells_image(cells):
    """The text rows as the VIC shows them: 24 lines of 320 colours."""
    img = [[BLACK] * (8 * TEXT_W) for _ in range(8 * TEXT_ROWS)]
    for i, (char, colour) in enumerate(cells):
        row, col = divmod(i, TEXT_W)
        for y, bits in enumerate(drawn(char)):
            if colour & MC_BIT:                 # multicolour: 00 black, 01 $d022, 10 $d023 (black), 11 the colour
                pix = [(BLACK, DGREY, BLACK, colour & 7)[bits >> 6 - 2 * k & 3] for k in range(4) for _ in (0, 1)]
            else:
                pix = [colour if bits & 0x80 >> x else BLACK for x in range(8)]
            img[8 * row + y][8 * col:8 * col + 8] = pix
    return img


# ------------------------------------------------------------ the number on a pad
# the digit lies in the middle of the pad (96 x 96 units; the craft standing there hides part of it):
# cells 8 units wide from DIGIT_X, 13 units deep down from DIGIT_Z (from the pad's near left corner,
# the glyph's top row the farthest). 3 cells = 24 wide, 5 = 65 deep: 36 left and right, 15 over and under.
DIGIT_X, DIGIT_Z, CELL_W, CELL_D = 36, 80, 8, 13
# every digit as rectangles (column, column after, row, row after)
RECTS = {
    1: ((1, 2, 0, 5), (0, 1, 1, 2), (0, 3, 4, 5)),
    2: ((0, 3, 0, 1), (2, 3, 1, 3), (0, 3, 2, 3), (0, 1, 3, 5), (0, 3, 4, 5)),
    3: ((0, 3, 0, 1), (0, 3, 2, 3), (0, 3, 4, 5), (2, 3, 0, 5)),
    4: ((0, 1, 0, 3), (0, 3, 2, 3), (2, 3, 0, 5)),
    5: ((0, 3, 0, 1), (0, 1, 0, 3), (0, 3, 2, 3), (2, 3, 2, 5), (0, 3, 4, 5)),
    6: ((0, 3, 0, 1), (0, 1, 0, 5), (0, 3, 2, 3), (2, 3, 2, 5), (0, 3, 4, 5)),
    7: ((0, 3, 0, 1), (2, 3, 0, 5)),
    8: ((0, 1, 0, 5), (2, 3, 0, 5), (0, 3, 0, 1), (0, 3, 2, 3), (0, 3, 4, 5)),
    9: ((0, 3, 0, 1), (0, 1, 0, 3), (2, 3, 0, 5), (0, 3, 2, 3), (0, 3, 4, 5)),
}


def digit_rects(number):
    """[(x0, x1, z0, z1)] in world units from the pad's near left corner, x0 < x1 and z0 < z1."""
    return [(DIGIT_X + CELL_W * ca, DIGIT_X + CELL_W * cb, DIGIT_Z - CELL_D * rb, DIGIT_Z - CELL_D * ra)
            for ca, cb, ra, rb in RECTS[number]]
