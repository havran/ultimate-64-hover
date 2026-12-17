"""The game on the landscape: visit all nine pads. Spec for mega/mission.asm.

The craft starts on pad 1. The radar's dots point to the target, the nearest pad not visited yet.
A landing on a pad not visited lights its number and scores 100 + the fuel left (0 .. 64) + a bonus
that falls with the time since the last new pad. A crash costs one of three lives and puts the craft
back on the pad it last stood on; with no life left, and a while after the ninth pad, a new game
starts.

The bar over the picture and the fuel gauge under it are the VIC's text in the game's own
characters, every symbol one hires 8 x 8 character (see hud_cells): the craft left (two characters
each, the halves in two colours), the sideways speed, the nine numbers (red = not visited, green =
visited, white = the target), the speed up or down and the score; the gauge is green, yellow under
half a tank, red under a quarter. A speed is green while the craft may land with it, red when that
would break it. Each pad also has its number painted on it.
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

BLACK, WHITE, RED, GREEN, YELLOW, DGREY, SHADE = 0, 1, 2, 5, 7, 11, 12
HALF_HI, QUARTER_HI = F.FUEL_MAX >> 9, F.FUEL_MAX >> 10   # fuel >> 8 under these: yellow, red

# the text around the picture: three rows of 40 cells (the bar, an empty one, the gauge), each one
# hires 8 x 8 character in its colour (0 .. 15) on black
TEXT_W, TEXT_ROWS = 40, 3
BLANK = (0,) * 8
LIFE_COL, SIDE_COL, SQUARE_COL, VERT_COL, SCORE_COL, SCORE_DIGITS = 0, 7, 13, 31, 36, 4   # squares: every other cell
LABEL_COL, BAR_COL, BAR_CELLS = 2, 6, 32            # in the third row
# 3 x 5 digits, rows from the top, bit 2 the left column
FONT = (0o75557, 0o26227, 0o71747, 0o71717, 0o55711, 0o74717, 0o74757, 0o71111, 0o75757, 0o75717,
        0o12421, 0o42124, 0o27222, 0o22272)     # 10 ..: left, right, up, down
LEFT_GLYPH, RIGHT_GLYPH, UP_GLYPH, DOWN_GLYPH = 10, 11, 12, 13
# the text's glyphs: 0 .. 9, left, right, up, down
GLYPHS = tuple(tuple(art.split()) for art in (
    "..####.. .##..##. .##..##. .##..##. .##..##. .##..##. ..####.. ........",
    "...##... ..###... ...##... ...##... ...##... ...##... .######. ........",
    "..####.. .##..##. .....##. ....##.. ...##... ..##.... .######. ........",
    ".#####.. .....##. .....##. ..####.. .....##. .....##. .#####.. ........",
    "....##.. ...###.. ..####.. .##.##.. .######. ....##.. ....##.. ........",
    ".######. .##..... .#####.. .....##. .....##. .##..##. ..####.. ........",
    "..####.. .##..... .##..... .#####.. .##..##. .##..##. ..####.. ........",
    ".######. .....##. ....##.. ...##... ..##.... ..##.... ..##.... ........",
    "..####.. .##..##. .##..##. ..####.. .##..##. .##..##. ..####.. ........",
    "..####.. .##..##. .##..##. ..#####. .....##. .....##. ..####.. ........",
    "....##.. ...##... ..##.... .##..... ..##.... ...##... ....##.. ........",
    "..##.... ...##... ....##.. .....##. ....##.. ...##... ..##.... ........",
    "...##... ..####.. .######. ...##... ...##... ...##... ...##... ........",
    "...##... ...##... ...##... ...##... .######. ..####.. ...##... ........"))
# the left half of a spare ship; the right one is its mirror, in another colour
SHIP = (".......#", "......##", ".....###", "....####", "...#####", "..######", ".###.###", ".#....##")
# the gauge's label, from line 1 of its row on
LETTERS = (("######..", "##......", "#####...", "##......", "##......", "##......"),     # F
           ("##..##..", "##..##..", "##..##..", "##..##..", "##..##..", ".####..."),     # U
           ("######..", "##......", "#####...", "##......", "##......", "######.."),     # E
           ("##......", "##......", "##......", "##......", "##......", "######.."))     # L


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
    return hires_char(("." * 8,) + LETTERS[i] + ("." * 8,))


def bar_char(part):
    """A cell of the gauge with 1 .. 4 of its pixel pairs lit."""
    line = "#" * (2 * part) + "." * (8 - 2 * part)
    return hires_char(["." * 8] + [line] * 6 + ["." * 8])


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
    out.update(bar_char(k) for k in range(1, 5))
    return out


def speeds(vx, vz, vy):
    """[(glyph, column, colour)] of the two speeds."""
    side = max(abs(vx), abs(vz))
    across = RED if side > F.LAND_VH else GREEN
    down = RED if vy < -F.LAND_VY else GREEN
    out = [(LEFT_GLYPH, SIDE_COL, across), (RIGHT_GLYPH, SIDE_COL + 1, across),
           (UP_GLYPH if vy >= 0 else DOWN_GLYPH, VERT_COL, down)]
    for value, col, colour in ((side >> 3, SIDE_COL + 2, across), (abs(vy) >> 2, VERT_COL + 1, down)):
        assert value < 1000
        out += [(value // 10 ** (2 - i) % 10, col + i, colour) for i in range(3)]
    return out


def hud_cells(visited, target, lives, score, vx=0, vz=0, vy=0, fuel=F.FUEL_MAX):
    """[(character, colour RAM)] of the three text rows."""
    cells = [(BLANK, WHITE)] * (TEXT_W * TEXT_ROWS)
    left, right = ship_chars()
    for i in range(lives):
        cells[LIFE_COL + 2 * i] = (left, WHITE)
        cells[LIFE_COL + 2 * i + 1] = (right, SHADE)
    for n in range(9):
        fill = WHITE if n == target else GREEN if visited >> n & 1 else RED
        cells[SQUARE_COL + 2 * n] = (square_char(n + 1), fill)
    glyphs = [(score // 10 ** (SCORE_DIGITS - 1 - i) % 10, SCORE_COL + i, WHITE) for i in range(SCORE_DIGITS)]
    for glyph, col, colour in glyphs + speeds(vx, vz, vy):
        cells[col] = (digit_char(glyph), colour)
    for i in range(len(LETTERS)):
        cells[2 * TEXT_W + LABEL_COL + i] = (letter_char(i), WHITE)
    lit = fuel >> 7 or int(fuel > 0)            # a last drop still shows
    high = fuel >> 8
    full = GREEN if high >= HALF_HI else YELLOW if high >= QUARTER_HI else RED
    for i in range(BAR_CELLS):
        part = max(0, min(4, lit - 4 * i))
        cells[2 * TEXT_W + BAR_COL + i] = (bar_char(part or 4), full if part else DGREY)
    return cells


def cells_image(cells):
    """The text rows as the VIC shows them: 24 lines of 320 colours."""
    img = [[BLACK] * (8 * TEXT_W) for _ in range(8 * TEXT_ROWS)]
    for i, (char, colour) in enumerate(cells):
        row, col = divmod(i, TEXT_W)
        for y, bits in enumerate(drawn(char)):
            img[8 * row + y][8 * col:8 * col + 8] = [colour if bits & 0x80 >> x else BLACK for x in range(8)]
    return img


# ------------------------------------------------------------ the number on a pad
# the digit lies on the left part of the pad, where the craft standing in the middle does not hide
# it: cells 8 units wide from DIGIT_X, 13 units deep down from DIGIT_Z (from the pad's near left
# corner, the glyph's top row the farthest)
DIGIT_X, DIGIT_Z, CELL_W, CELL_D = 2, 92, 8, 13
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
