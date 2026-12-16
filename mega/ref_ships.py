"""Reference of mega/ships.asm: the ship scene of ref/scene.py in 16 colours, 160 x 76 pixels.

The geometry, the culling, the light and the rasteriser are ref/scene.py's. Only the screen is lower
(ROWS rows, centred at ROWS / 2) and a face's level picks two VIC colours for a checkerboard."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "ref"))
import scene as S  # noqa: E402

W = 160
ROWS = 76               # 19 character rows: one left out above the picture, five below it
CY = ROWS // 2
DECAL = 8               # the colour table of the flat details (engines, windows)

# dark to light, VIC colour numbers; one ramp per ship
RAMPS = [
    (11, 12, 15, 1),            # grey
    (6, 14, 3, 1),              # blue
    (9, 2, 8, 10, 7),           # red, orange
    (11, 5, 13, 1),             # green
    (9, 8, 7, 1),               # orange, yellow
    (6, 4, 10, 15),             # purple, pink
    (6, 14, 3, 13),             # light blue, cyan
    (9, 8, 10, 15),             # brown, sand
]
DECALS = {5: (6, 14), 12: (7, 8)}      # the fixed levels of the details: windows, engine glow


def pair(ramp, level):
    """The two colours of a level (1 .. 12) in a ramp; the same twice for a flat colour."""
    if ramp == DECAL and level in DECALS:
        return DECALS[level]
    colours = RAMPS[ramp % len(RAMPS)]
    steps = 2 * (len(colours) - 1)                  # half steps are checkerboards
    q = (max(0, level - 2) * steps + 5) // 10
    return colours[q // 2], colours[(q + 1) // 2]


def blank():
    return [[0] * W for _ in range(ROWS)]


def draw_poly(img, pts, ramp, level):
    """Fill a polygon with ref/scene.py's spans; rows outside 0 .. ROWS - 1 are left out."""
    colours = pair(ramp, level)
    spans = []
    S.on_span = lambda y, left, right: spans.append((y, left, right))
    try:
        S.draw_poly([[0] * S.W for _ in range(S.H)], pts, level, bottom=ROWS)
    finally:
        S.on_span = None
    for y, left, right in spans:
        for x in range(left, right):
            img[y][x] = colours[(x + y) & 1]


def render(poses, ids):
    """Draw the ships given as (angles, position), far to near; ids are their numbers."""
    img = blank()
    for (angles, pos), ship in zip(poses, ids):
        sx, sy, levels = S.transform(angles, pos, cy=CY)
        for (idx, _, parent, _), level in zip(S.FACES, levels):
            if level:
                draw_poly(img, [(sx[k], sy[k]) for k in idx], ship if parent is None else DECAL, level)
    return img


def frame(nobj, t):
    order = S.draw_order(nobj, t)
    return render([S.state(i, t) for i in order], order)


def buffer(img):
    """The bytes of the 6502's buffer: per row 80 bytes, the left pixel in the low nibble."""
    return [bytes(row[x] | row[x + 1] << 4 for x in range(0, W, 2)) for row in img]
