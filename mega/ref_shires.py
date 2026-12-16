"""Reference of mega/shires.asm: the ship scene in 256 x 152 hires pixels, 16 colours.

As mega/ref_ships.py, with the screen offsets of the projection doubled (hires pixels are half as
wide and half as high as the logical pixels of ref/scene.py) and spans ending at x = 255 at most."""
import ref_ships as M

S, R = M.S, M.S.R
W, H = 256, 152
SCRW = 255              # the last column is never drawn: x stays in a byte
CX, CY = W // 2, H // 2


def project(coord, recip):
    off = (abs(coord) * recip) >> 7
    return -off if coord < 0 else off


def transform(angles, pos):
    """ref/scene.py's transform with this screen."""
    saved = R.project, R.SCR_CX
    R.project, R.SCR_CX = project, CX
    try:
        return S.transform(angles, pos, cy=CY)
    finally:
        R.project, R.SCR_CX = saved


def blank():
    return [[0] * W for _ in range(H)]


def draw_poly(img, pts, ramp, level):
    colours = M.pair(ramp, level)
    spans = []
    saved = S.W, S.H
    S.W, S.H = SCRW, H
    S.on_span = lambda y, left, right: spans.append((y, left, right))
    try:
        S.draw_poly([[0] * W for _ in range(H)], pts, level, bottom=H)
    finally:
        S.on_span = None
        S.W, S.H = saved
    for y, left, right in spans:
        for x in range(left, right):
            img[y][x] = colours[(x + y) & 1]


def render(poses, ids):
    img = blank()
    for (angles, pos), ship in zip(poses, ids):
        sx, sy, levels = transform(angles, pos)
        for (idx, _, parent, _), level in zip(S.FACES, levels):
            if level:
                draw_poly(img, [(sx[k], sy[k]) for k in idx], ship if parent is None else M.DECAL, level)
    return img


def frame(nobj, t):
    order = S.draw_order(nobj, t)
    return render([S.state(i, t) for i in order], order)


def buffer(img):
    """The bytes of the 6502's buffer: per row 128 bytes, the left pixel in the low nibble."""
    return [bytes(row[x] | row[x + 1] << 4 for x in range(0, W, 2)) for row in img]
