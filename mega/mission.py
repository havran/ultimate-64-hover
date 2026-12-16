"""The game on the landscape: visit all nine pads. Spec for mega/mission.asm.

The craft starts on pad 1. The radar's dots point to the target, the nearest pad not visited yet.
A landing on a pad not visited lights its number and scores 100 + the fuel left (0 .. 64) + a bonus
that falls with the time since the last new pad. A crash costs one of three lives and puts the craft
back on the pad it last stood on; with no life left, and a while after the ninth pad, a new game
starts.

The bar over the landscape: the craft left (small ships), the sideways speed, the nine numbers
(red = not visited, green = visited, the target framed), the speed up or down and the score. A
speed is green while the craft may land with it, red when that would break it. Under the landscape
is the fuel gauge: green, yellow under half a tank, red under a quarter. Each pad also has its
number painted on it.
"""
import lander_fly as F
HUD_TOP, HUD_H = 0, 12          # the bar's rows
FUEL_TOP = 132                  # the fuel gauge's rows from here; the landscape is between the two
LIVES = 3
BONUS, BONUS_TICKS = 200, 8     # the bonus falls by one every so many ticks
WIN_TICKS = 250                 # this long after the ninth pad a new game starts
NONE = 255                      # no target

RED, GREEN, WHITE, GREY, BLACK = 2, 5, 1, 15, 0
YELLOW, DGREY = 7, 11
# the gauge: "FUEL", then a byte of the bar for every 128 of fuel
LABEL_BYTE, BAR_BYTE, BAR_BYTES, BAR_ROWS = 4, 22, F.FUEL_MAX >> 7, (3, 9)
HALF_HI, QUARTER_HI = F.FUEL_MAX >> 9, F.FUEL_MAX >> 10   # fuel >> 8 under these: yellow, red
# pixels are two to a byte, so everything in the bar stands on even columns: bytes of the picture
LIFE_BYTE, LIFE_STEP = 1, 7
HICON_BYTE, HSPEED_BYTE = 23, 31        # "<>" and three digits: the faster sideways speed / 8
SQUARE_BYTE, SQUARE_STEP, SQUARE_W = 45, 8, 7
VICON_BYTE, VSPEED_BYTE = 120, 125      # an arrow and three digits: the speed up or down / 4
SCORE_BYTE, SCORE_STEP, SCORE_DIGITS = 141, 4, 4
# 3 x 5 digits, rows from the top, bit 2 the left column
FONT = (0o75557, 0o26227, 0o71747, 0o71717, 0o55711, 0o74717, 0o74757, 0o71111, 0o75757, 0o75717,
        0o12421, 0o42124, 0o27222, 0o22272,     # 10 ..: left, right, up, down
        0o74644, 0o55557, 0o74647, 0o44447)     # 14 ..: F U E L
LEFT_GLYPH, RIGHT_GLYPH, UP_GLYPH, DOWN_GLYPH = 10, 11, 12, 13
# a spare ship, 8 rows of 12 pixels: . black, w white, g grey
SHIP = ("............",
        ".....ww.....",
        "....wwgg....",
        "...wwwggg...",
        "..wwwwgggg..",
        ".wwwwwggggg.",
        "gg..gggg..gg",
        "............")
SHIP_TOP = 2                    # rows below HUD_TOP


def glyph_row(digit, row):
    """The three columns of a digit's row, left first."""
    bits = FONT[digit] >> (3 * (4 - row))
    return [bits >> 2 & 1, bits >> 1 & 1, bits & 1]


def speeds(vx, vz, vy):
    """[(glyph, byte, colour)] of the two speeds."""
    side = max(abs(vx), abs(vz))
    across = RED if side > F.LAND_VH else GREEN
    down = RED if vy < -F.LAND_VY else GREEN
    out = [(LEFT_GLYPH, HICON_BYTE, across), (RIGHT_GLYPH, HICON_BYTE + 4, across),
           (UP_GLYPH if vy >= 0 else DOWN_GLYPH, VICON_BYTE, down)]
    for value, left, colour in ((side >> 3, HSPEED_BYTE, across), (abs(vy) >> 2, VSPEED_BYTE, down)):
        assert value < 1000
        out += [(value // 10 ** (2 - i) % 10, left + SCORE_STEP * i, colour) for i in range(3)]
    return out


def gauge(img, fuel):
    """The fuel gauge into the picture's last rows."""
    def byte(x, y, colour):
        img[FUEL_TOP + y][2 * x:2 * x + 2] = [colour] * 2

    n = fuel >> 7 or int(fuel > 0)              # a last drop still shows
    high = fuel >> 8
    colour = GREEN if high >= HALF_HI else YELLOW if high >= QUARTER_HI else RED
    for i in range(BAR_BYTES):
        for y in range(*BAR_ROWS):
            byte(BAR_BYTE + i, y, colour if i < n else DGREY)
    for i in range(4):
        for row in range(5):
            for x, on in enumerate(glyph_row(14 + i, row)):
                byte(LABEL_BYTE + SCORE_STEP * i + x, 1 + 2 * row, WHITE if on else BLACK)
                byte(LABEL_BYTE + SCORE_STEP * i + x, 2 + 2 * row, WHITE if on else BLACK)


def hud(img, visited, target, lives, score, vx=0, vz=0, vy=0, fuel=F.FUEL_MAX):
    """The bar and the gauge into the picture."""
    gauge(img, fuel)
    def byte(x, y, colour):
        img[HUD_TOP + y][2 * x:2 * x + 2] = [colour] * 2

    for i in range(LIVES):
        for y, line in enumerate(SHIP):
            for x, ch in enumerate(line):
                img[HUD_TOP + SHIP_TOP + y][2 * (LIFE_BYTE + LIFE_STEP * i) + x] = \
                    {"w": WHITE, "g": GREY}.get(ch, BLACK) if i < lives else BLACK
    for n in range(9):
        left = SQUARE_BYTE + SQUARE_STEP * n
        fill = GREEN if visited >> n & 1 else RED
        for y in range(12):
            for x in range(SQUARE_W):
                frame = n == target and (y in (0, 11) or x in (0, SQUARE_W - 1))
                byte(left + x, y, WHITE if frame else fill)
        for row in range(5):
            for x, on in enumerate(glyph_row(n + 1, row)):
                if on:
                    byte(left + 2 + x, 1 + 2 * row, WHITE)
                    byte(left + 2 + x, 2 + 2 * row, WHITE)
    glyphs = [(score // 10 ** (SCORE_DIGITS - 1 - i) % 10, SCORE_BYTE + SCORE_STEP * i, WHITE)
              for i in range(SCORE_DIGITS)]
    for glyph, left, colour in glyphs + speeds(vx, vz, vy):
        for row in range(5):
            for x, on in enumerate(glyph_row(glyph, row)):
                byte(left + x, 1 + 2 * row, colour if on else BLACK)
                byte(left + x, 2 + 2 * row, colour if on else BLACK)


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
