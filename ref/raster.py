"""Reference renderer. This file is the spec: the 6502 code must match it bit for bit.

Integer math only. Screen is 160x100 logical pixels in C64 multicolor bitmap mode,
each logical row covering two raster lines. Color values are 0..3:
black, dark grey, light grey, white.
"""
import math

W, H = 160, 100
SCR_CX, SCR_CY = 80, 50

HALF = 36            # cube half edge, model units
DIST = 240           # camera distance
FOCAL = 175
AMBIENT = 2          # darkest visible shade level
MAXLEVEL = 12

START = (20, 30, 8)  # angles of frame 0, 256 units per turn
STEP = (2, 3, 1)     # angle increment per frame


def s8(v):
    """Low byte of v read as a signed number."""
    v &= 0xFF
    return v - 256 if v >= 128 else v


SIN = [int(round(127 * math.sin(2 * math.pi * i / 256))) for i in range(256)]


def _recip(i):
    z = max(-64, min(63, s8(i)))
    return int(round(FOCAL * 256 / (DIST + z)))


def _shade(i):
    d = max(0, s8(i))
    return min(MAXLEVEL, AMBIENT + d * (MAXLEVEL - AMBIENT + 1) // 128)


RECIP = [_recip(i) for i in range(256)]   # indexed by z & 255
SHADE = [_shade(i) for i in range(256)]   # indexed by (n . l) & 255


def _normalize(v):
    n = math.sqrt(sum(c * c for c in v))
    return tuple(int(round(127 * c / n)) for c in v)


LIGHT = _normalize((-0.4, -0.55, -0.73))   # direction towards the light

# Cube: x right, y down, z away from the camera.
VERTS = [(HALF if i & 1 else -HALF,
          HALF if i & 2 else -HALF,
          HALF if i & 4 else -HALF) for i in range(8)]


def _faces():
    faces = []
    for axis in range(3):
        for sign in (-1, 1):
            u, v = [a for a in range(3) if a != axis]
            quad = []
            for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                p = [0, 0, 0]
                p[axis], p[u], p[v] = sign * HALF, su * HALF, sv * HALF
                quad.append(VERTS.index(tuple(p)))
            a, b, c = (VERTS[k] for k in quad[:3])
            e1 = [b[k] - a[k] for k in range(3)]
            e2 = [c[k] - a[k] for k in range(3)]
            cr = (e1[1] * e2[2] - e1[2] * e2[1],
                  e1[2] * e2[0] - e1[0] * e2[2],
                  e1[0] * e2[1] - e1[1] * e2[0])
            # a face turned to the camera must have a positive screen cross product
            if cr[axis] * sign > 0:
                quad.reverse()
            normal = [0, 0, 0]
            normal[axis] = 127 * sign
            faces.append((tuple(quad), tuple(normal)))
    return faces


FACES = _faces()


def rot2(p, q, angle):
    s = SIN[angle & 255]
    c = SIN[(angle + 64) & 255]
    return (p * c - q * s) >> 7, (p * s + q * c) >> 7


def matrix(a, b, c):
    """Rotation matrix as three columns: rotate about y by b, then x by a, then z by c."""
    sb = SIN[b & 255]
    cb = SIN[(b + 64) & 255]
    cols = [[cb, 0, -sb], [0, 127, 0], [sb, 0, cb]]
    for col in cols:
        col[1], col[2] = rot2(col[1], col[2], a)
        col[0], col[1] = rot2(col[0], col[1], c)
    return cols


def dot3(a, b):
    return s8((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) >> 7)


def project(coord, recip):
    off = (abs(coord) * recip) >> 8
    return -off if coord < 0 else off


def geometry(a, b, c):
    """Return (sx[8], sy[8], level[6]); level 0 means the face is culled."""
    cols = matrix(a, b, c)
    rows = [[cols[j][i] for j in range(3)] for i in range(3)]
    sx, sy = [], []
    for v in VERTS:
        x, y, z = (dot3(rows[i], v) for i in range(3))
        r = RECIP[z & 255]
        sx.append(SCR_CX + project(x, r))
        sy.append(SCR_CY + project(y, r))
    light_model = [dot3(cols[j], LIGHT) for j in range(3)]
    levels = []
    for quad, normal in FACES:
        i0, i1, i2 = quad[:3]
        cross = ((sx[i1] - sx[i0]) * (sy[i2] - sy[i0])
                 - (sy[i1] - sy[i0]) * (sx[i2] - sx[i0]))
        levels.append(SHADE[dot3(normal, light_model) & 255] if cross > 0 else 0)
    return sx, sy, levels


def frame_angles(n):
    return tuple((START[k] + n * STEP[k]) & 255 for k in range(3))


# ---------------------------------------------------------------- rasterizer

BAYER = ((0, 2), (3, 1))


TWO = 16        # levels TWO + k, k = 0..4: black and colour %11 only, k of 4 pixels in 4 are %11


def dither(level, x, y):
    if level >= TWO:
        return 3 if BAYER[y & 1][x & 1] < level - TWO else 0
    return (level >> 2) + (1 if BAYER[y & 1][x & 1] < (level & 3) else 0)


def draw_poly(img, pts, level):
    """Fill a polygon. Spans and rows are half open: [left, right), [ymin, ymax)."""
    ys = [p[1] for p in pts]
    ymin, ymax = min(ys), max(ys)
    left = [255] * (H + 1)
    right = [0] * (H + 1)
    for i in range(len(pts)):
        (x0, y0), (x1, y1) = pts[i], pts[(i + 1) % len(pts)]
        if y0 == y1:
            continue
        if y0 > y1:
            x0, y0, x1, y1 = x1, y1, x0, y0
        slope = (abs(x1 - x0) << 8) // (y1 - y0)
        if x1 < x0:
            slope = -slope
        x = (x0 << 8) + 128
        for y in range(y0, y1):
            px = x >> 8
            left[y] = min(left[y], px)
            right[y] = max(right[y], px)
            x += slope
    for y in range(ymin, ymax):
        for px in range(left[y], right[y]):
            img[y][px] = dither(level, px, y)


def blank():
    return [[0] * W for _ in range(H)]


def draw_scene(sx, sy, levels):
    img = blank()
    for (quad, _), level in zip(FACES, levels):
        if level:
            draw_poly(img, [(sx[k], sy[k]) for k in quad], level)
    return img


FONT = ("111101101101111", "010110010010111", "111001111100111", "111001111001111",
        "101101111001001", "111100111001111", "111100111101111", "111001001001001",
        "111101111101111", "111101111001111", "000000000000000")   # 10 = blank


def draw_fps(img, fps):
    """Three 3x5 digits in a black box, top right, color 3; leading zeros blank."""
    fps = min(fps, 999)
    hundreds, tens = fps // 100, fps // 10 % 10
    for x0, digit in ((W - 12, hundreds or 10), (W - 8, tens if tens or hundreds else 10),
                      (W - 4, fps % 10)):
        for row in range(5):
            for x in range(4):
                img[1 + row][x0 + x] = 3 if x < 3 and FONT[digit][row * 3 + x] == "1" else 0


def to_bitmap(img):
    """8000 byte multicolor bitmap."""
    out = bytearray(8000)
    for y in range(H):
        for x in range(W):
            v = img[y][x]
            if v:
                at = (y // 4) * 320 + (x // 4) * 8 + (y % 4) * 2
                out[at] |= v << (6 - 2 * (x & 3))
                out[at + 1] |= v << (6 - 2 * (x & 3))
    return out


def check_bounds(angle_list):
    """Assert the assumptions the 6502 code relies on (no clipping, 8 bit differences)."""
    for ang in angle_list:
        sx, sy, levels = geometry(*ang)
        assert 0 <= min(sx) and max(sx) < W, (ang, sx)
        assert 0 <= min(sy) and max(sy) < H, (ang, sy)
        assert max(sx) - min(sx) <= 127 and max(sy) - min(sy) <= 127, ang
        assert any(levels), ang
