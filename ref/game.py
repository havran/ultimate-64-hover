"""Spec of the game screen (ship.asm -D GAME=1), see the Patrol plan in docs/HISTORY.md, stage 1.

    character rows 0-1     hires text
    character rows 2-18    multicolor 3D view, logical rows 8-75
    character rows 19-24   hires dashboard

A raster interrupt switches between hires and multicolor; the bitmap is the same
one. The dashboard and the labels are drawn once into both buffers, the changing
text into the back buffer every frame.
"""
import math

import models as M
import raster as R
import scene as S

VIEW_TOP, VIEW_BOTTOM, VIEW_CY = 8, 76, 42          # logical rows, centre of the projection
VIEW = (VIEW_TOP, VIEW_BOTTOM, VIEW_CY)
DASH_ROW = 19                                       # first character row of the dashboard
DASH_ROWS = 25 - DASH_ROW

# ship 0 turns in the middle, the others are pulled towards the smaller view
OBJECTS = [dict(M.VIEW_OBJECTS[0], base=(0, 0, 450))] + [
    dict(o, base=(o["base"][0], int(o["base"][1] * 2 / 3), o["base"][2]),
         amp=(o["amp"][0], o["amp"][1] * 2 // 3, o["amp"][2])) for o in M.VIEW_OBJECTS[1:]]

# ---------------------------------------------------------------- font

# 5 x 7 pixels in an 8 x 8 cell, one hex byte per row; the eighth row stays empty
_FONT = {
    " ": "00000000000000", "A": "0E11111F111111", "B": "1E11111E11111E", "C": "0E11101010110E",
    "D": "1C12111111121C", "E": "1F10101E10101F", "F": "1F10101E101010", "G": "0E11101713110F",
    "H": "1111111F111111", "I": "0E04040404040E", "J": "0702020202120C", "K": "11121418141211",
    "L": "1010101010101F", "M": "111B1515111111", "N": "11111915131111", "O": "0E11111111110E",
    "P": "1E11111E101010", "Q": "0E11111115120D", "R": "1E11111E141211", "S": "0F10100E01011E",
    "T": "1F040404040404", "U": "1111111111110E", "V": "11111111110A04", "W": "1111111515150A",
    "X": "11110A040A1111", "Y": "1111110A040404", "Z": "1F01020408101F",
    "0": "0E11131519110E", "1": "040C040404040E", "2": "0E11010204081F", "3": "1F02040201110E",
    "4": "02060A121F0202", "5": "1F101E0101110E", "6": "0608101E11110E", "7": "1F010204080808",
    "8": "0E11110E11110E", "9": "0E11110F01020C",
    ".": "00000000000C0C", ":": "000C0C000C0C00", "-": "0000001F000000", "/": "00010204081000",
}
CHARS = M.CHARS + ".:-/"        # glyph number = position here


def glyph(char):
    """8 bytes of a character."""
    rows = bytes.fromhex(_FONT[char])
    return [b << 2 for b in rows] + [0]


def _text(bits, x, y, string):
    for i, char in enumerate(string):
        for row, b in enumerate(glyph(char)):
            for k in range(8):
                if b & (0x80 >> k):
                    bits[y + row][x + 8 * i + k] = 1


# ---------------------------------------------------------------- layout

# (character row, column, text, screen byte: ink << 4 | paper)
LABELS = [
    (0, 0, "SCORE 000000", 0x10),
    (0, 33, "FPS", 0x10),
    (1, 0, "TARGET", 0x70),
]
NAME_ROW, NAME_COL = 1, 7       # model name of the first ship, 12 characters
FPS_ROW, FPS_COL = 0, 37        # 3 digits
TEXT_COLOURS = (0x10, 0x70)     # the two text rows


def _dashboard():
    """(bits[48][320], colours[6][40]) of the dashboard; its first line stays empty."""
    width, height = 320, DASH_ROWS * 8
    bits = [[0] * width for _ in range(height)]
    colours = [[0xC0] * 40 for _ in range(DASH_ROWS)]

    def dot(x, y):
        if 0 <= x < width and 1 <= y < height:
            bits[y][x] = 1

    def line(x0, y0, x1, y1, step=1):
        n = max(abs(x1 - x0), abs(y1 - y0), 1)
        for i in range(0, n + 1, step):
            dot(x0 + (x1 - x0) * i // n, y0 + (y1 - y0) * i // n)

    def paint(row, col, cols, byte):
        for c in range(col, col + cols):
            colours[row][c] = byte

    line(0, 2, width - 1, 2)                                # separator under the view

    # radar: ellipse, axes and the two edges of the field of view
    cx, cy, rx, ry = 160, 27, 66, 19
    for i in range(720):
        a = 2 * math.pi * i / 720
        dot(int(round(cx + rx * math.cos(a))), int(round(cy + ry * math.sin(a))))
    line(cx - rx, cy, cx + rx, cy, 3)
    line(cx, cy - ry, cx, cy + ry, 3)
    line(cx, cy, cx - 36, cy - 16)
    line(cx, cy, cx + 36, cy - 16)
    for row in range(1, DASH_ROWS):
        paint(row, 11, 18, 0x50)

    def bar(row, x, w, filled, byte):
        y = row * 8 + 1
        line(x, y, x + w - 1, y)
        line(x, y + 5, x + w - 1, y + 5)
        line(x, y, x, y + 5)
        line(x + w - 1, y, x + w - 1, y + 5)
        for yy in range(y + 2, y + 4) if filled else ():
            line(x + 2, yy, x + 2 + (w - 5) * filled // 100, yy)
        paint(row, x // 8, (x + w - 1) // 8 - x // 8 + 1, byte)

    def label(row, col, string, byte=0xF0):
        _text(bits, col * 8, row * 8, string)
        paint(row, col, len(string), byte)

    label(1, 0, "SPEED")
    bar(1, 56, 32, 50, 0x30)
    label(3, 0, "ENERGY")
    bar(3, 56, 32, 100, 0x50)
    label(5, 0, "SHIELD")
    bar(5, 56, 32, 100, 0x50)
    label(1, 30, "WAVE 01")
    label(3, 30, "LASER")
    bar(3, 280, 40, 0, 0x20)
    return bits, colours


DASH_BITS, DASH_COLOURS = _dashboard()


def cell_bytes(bits):
    """Hires bitmap bytes, in C64 order, of an image whose height is a multiple of 8."""
    out = bytearray()
    for top in range(0, len(bits), 8):
        for col in range(40):
            for line in range(8):
                row = bits[top + line]
                out.append(sum(0x80 >> k for k in range(8) if row[col * 8 + k]))
    return out


def text_bits(name, fps):
    """The two text rows, 16 x 320."""
    bits = [[0] * 320 for _ in range(16)]
    for row, col, string, _ in LABELS:
        _text(bits, col * 8, row * 8, string)
    _text(bits, NAME_COL * 8, NAME_ROW * 8, name.upper().ljust(M.NAMELEN)[:M.NAMELEN])
    _text(bits, FPS_COL * 8, FPS_ROW * 8, "%3d" % min(fps, 999))
    return bits


# ---------------------------------------------------------------- view

# multicolor colour 3 (white), logical pixels around the centre of the view
CROSSHAIR = [(80, VIEW_CY + d) for d in (-4, -3, 3, 4)] + [(80 + d, VIEW_CY) for d in (-5, -4, 4, 5)]


def poses(n, t):
    return [S.state(i, t, OBJECTS) for i in range(n)]


def draw_order(n, t):
    p = poses(n, t)
    return sorted(range(n), key=lambda i: (-p[i][1][2], i))


def view(m, t, n=1):
    """3D part of the screen: logical image, polygon count, colour cells."""
    p = poses(n, t)
    order = draw_order(n, t)
    shown = [(m + i) % len(M.MODELS) for i in order]
    img, polygons, cells = S.render([p[i] for i in order], models=[M.MODELS[k][1:] for k in shown],
                                    ramps=[M.ramp(k) for k in shown], view=VIEW)
    for x, y in CROSSHAIR:
        img[y][x] = 3
    return img, polygons, cells


# ---------------------------------------------------------------- whole screen

def bitmap(m, img, fps=0):
    """The 8000 bytes of a finished buffer."""
    out = bytearray(R.to_bitmap(img))
    out[0:640] = cell_bytes(text_bits(M.MODELS[m][0], fps))
    out[DASH_ROW * 320:8000] = cell_bytes(DASH_BITS)
    return out


def hud_cells():
    """{screen offset: colour byte} of the text rows and the dashboard."""
    cells = {row * 40 + col: TEXT_COLOURS[row] for row in range(2) for col in range(40)}
    for row in range(DASH_ROWS):
        for col in range(40):
            cells[(DASH_ROW + row) * 40 + col] = DASH_COLOURS[row][col]
    return cells


def screen_colours(m, img, cells, fps=0):
    """VIC colour number of every hires pixel, as on the screen (200 x 320)."""
    text = text_bits(M.MODELS[m][0], fps)
    hud = hud_cells()
    out = []
    for y in range(200):
        line = []
        for x in range(320):
            at = (y // 8) * 40 + x // 8
            if y < 16 or y >= DASH_ROW * 8:
                bit = text[y][x] if y < 16 else DASH_BITS[y - DASH_ROW * 8][x]
                line.append(hud[at] >> 4 if bit else hud[at] & 15)
            else:
                v = img[y // 2][x // 2]
                byte = cells.get(at, 0)
                line.append((0, byte >> 4, byte & 15, 1)[v])
        out.append(line)
    return out
