"""Reference for the victory scene (victory.asm must match it exactly): the player's craft, large and in
detail, turning over a moving field of stars, on the whole screen, borders included.

The picture: 384 x 128 pixels of any of the 16 colours, a pixel two raster lines high. The VIC's display
is off, so the border covers the screen and the CPU writes every pixel to $d020 in step with the beam. A
byte holds two pixels, the left one in its low half. The buffer goes by columns: byte b of row y is at
b * 128 + y.

Integers only, as the 6502 computes them.

    python mega/ref_victory.py out.png      a few pictures of the turn
"""
import math
import os
import struct
import sys
import zlib

W, H, COLS = 384, 128, 192
CX, CY = 192, 64
PALETTE = [(0, 0, 0), (255, 255, 255), (136, 57, 50), (103, 182, 189), (139, 63, 150), (85, 160, 73), (64, 49, 141),
           (191, 206, 114), (139, 84, 41), (87, 66, 0), (184, 105, 98), (80, 80, 80), (120, 120, 120),
           (148, 224, 137), (120, 105, 196), (159, 159, 159)]

# ------------------------------------------------------------------ materials: 16 levels, dark to light
BLACK, WHITE, RED, CYAN, PURPLE, GREEN, BLUE, YELLOW, ORANGE, BROWN, LRED, DGREY, GREY, LGREEN, LBLUE, LGREY = range(16)


def ramp(*colours):
    """16 levels over the colours, with a checkerboard of two neighbours between them."""
    steps = [(a, a) for a in colours]
    both = []
    for a, b in zip(colours, colours[1:]):
        both += [(a, a), (a, b)]
    both.append(steps[-1])
    return [both[min(len(both) - 1, i * len(both) // 16)] for i in range(16)]


MATERIALS = {
    "hull": ramp(DGREY, GREY, LGREY, WHITE),
    "dark": ramp(DGREY, GREY, LGREY),
    "red": ramp(BROWN, RED, LRED),
    "blue": ramp(BLUE, LBLUE, CYAN),
    "glass": ramp(BLUE, LBLUE, CYAN, WHITE),
    "orange": ramp(BROWN, ORANGE, LRED, YELLOW),
    "window": ramp(YELLOW, YELLOW),
    "glow": ramp(ORANGE, YELLOW),
    "fire": ramp(YELLOW, WHITE),
}
MATERIAL_NAMES = list(MATERIALS)
AMBIENT = 2

# ------------------------------------------------------------------ the model: x right, y down, z forward (nose)
HEX = ((0, 112), (84, 38), (94, -66), (0, -112), (-94, -66), (-84, 38))


class Model:
    def __init__(self):
        self.verts = []
        self.faces = []                 # dict: ids, mat, decal, normal, thr
        self.parts = []                 # (first face, end, the hull's face it stands on, its centre's vertex)

    def v(self, *p):
        p = tuple(int(round(c)) for c in p)
        assert max(abs(c) for c in p) <= 127 and math.sqrt(sum(c * c for c in p)) <= 127, p
        self.verts.append(p)
        return len(self.verts) - 1

    def ring(self, s, y, dz=0.0):
        return [self.v(x * s, y, z * s + dz) for x, z in HEX]

    def normal(self, ids):
        """Newell's normal, not of unit length."""
        n = [0.0, 0.0, 0.0]
        for i, j in zip(ids, list(ids[1:]) + [ids[0]]):
            a, b = self.verts[i], self.verts[j]
            for k in range(3):
                n[k] += (a[(k + 1) % 3] - b[(k + 1) % 3]) * (a[(k + 2) % 3] + b[(k + 2) % 3])
        size = math.sqrt(sum(c * c for c in n))
        return [c / size for c in n]

    def face(self, ids, mat, inside=None, out=None):
        """A convex polygon; its outside is away from the point `inside`, or along `out`."""
        ids = list(ids)
        n = self.normal(ids)
        mid = [sum(self.verts[i][k] for i in ids) / len(ids) for k in range(3)]
        way = out if out is not None else [mid[k] - inside[k] for k in range(3)]
        if sum(a * b for a, b in zip(n, way)) < 0:
            ids.reverse()
            n = [-c for c in n]
        self.faces.append(dict(ids=ids, mat=mat, decal=False, normal=n, mid=mid))
        return len(self.faces) - 1

    def decal(self, corners, mat):
        """A polygon on the last face that is no decal: corners as (u, v) in its first four vertices, or
        a number: the face shrunk about its middle."""
        base = next(f for f in reversed(self.faces) if not f["decal"])
        pts = [self.verts[i] for i in base["ids"]]
        if isinstance(corners, (int, float)):
            new = [[base["mid"][k] + corners * (p[k] - base["mid"][k]) for k in range(3)] for p in pts]
        else:
            new = []
            for u, w in corners:
                top = [pts[0][k] + u * (pts[1][k] - pts[0][k]) for k in range(3)]
                low = [pts[3][k] + u * (pts[2][k] - pts[3][k]) for k in range(3)]
                new.append([top[k] + w * (low[k] - top[k]) for k in range(3)])
        ids = [self.v(*p) for p in new]
        self.faces.append(dict(ids=ids, mat=mat, decal=True, normal=base["normal"], mid=base["mid"]))

    def box(self, x0, x1, y0, y1, z0, z1, mats, grow=0):
        """mats: side, top, bottom, front (z1), back (z0). grow: the back is so much bigger all round."""
        a = [self.v(x, y, z1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
        b = [self.v(x, y, z0) for x, y in ((x0 - grow, y0 - grow), (x1 + grow, y0 - grow), (x1 + grow, y1 + grow),
                                           (x0 - grow, y1 + grow))]
        c = ((x0 + x1) / 2.0, (y0 + y1) / 2.0, (z0 + z1) / 2.0)
        side, top, bottom, front, back = mats
        for k, m in ((0, top), (1, side), (2, bottom), (3, side)):
            j = (k + 1) % 4
            self.face((a[k], a[j], b[j], b[k]), m, c)
        self.face(a, front, c)
        self.face(b, back, c)
        return c


def build():
    m = Model()
    o = (0, 8, 0)
    upper, lower = m.ring(1.0, 1), m.ring(1.0, 13)
    deck, belly, keel = m.ring(0.64, -15), m.ring(0.68, 29), m.ring(0.30, 36)
    top = m.face(deck, "hull", o)                                   # the deck, an arrow on its nose
    arrow = [m.v(0, -15, 62), m.v(16, -15, 40), m.v(0, -15, 46), m.v(-16, -15, 40)]
    for ids in ((arrow[0], arrow[1], arrow[2]), (arrow[0], arrow[2], arrow[3])):
        f = dict(m.faces[top], ids=list(ids), mat="red", decal=True)
        if m.normal(ids)[1] > 0:
            f["ids"].reverse()
        m.faces.append(f)
    sides = []
    for k in range(6):
        j = (k + 1) % 6
        m.face((upper[k], upper[j], deck[j], deck[k]), "hull", o)               # the slope and its panel
        m.decal(0.62, ("red", "dark", "blue", "blue", "dark", "red")[k])
        sides.append(m.face((upper[k], upper[j], lower[j], lower[k]), "dark", o))      # the rim and its windows
        m.decal(((0.2, 0.25), (0.8, 0.25), (0.8, 0.7), (0.2, 0.7)), "window")
        m.face((lower[k], lower[j], belly[j], belly[k]), "hull", o)             # the belly
        m.face((belly[k], belly[j], keel[j], keel[k]), "dark", o)
    m.face(keel, "glow", o)                                                     # the engine
    m.decal(0.6, "fire")
    hull = (0, len(m.faces))

    def part(on, centre, first):
        m.parts.append((first, len(m.faces), on, m.v(*centre)))

    first = len(m.faces)                                                        # the canopy
    low, high = m.ring(0.40, -15, 6), m.ring(0.20, -38, -2)
    c = (0, -25, 2)
    for k in range(6):
        j = (k + 1) % 6
        m.face((low[k], low[j], high[j], high[k]), "dark", c)
        m.decal(0.74, "glass")
    m.face(high, "hull", c)
    m.decal(0.5, "red")
    part(top, c, first)
    for s in (-1, 1):                                                           # the fins
        first = len(m.faces)
        ids = [m.v(*p) for p in ((s * 37, -15, -8), (s * 47, -46, -44), (s * 47, -46, -62), (s * 37, -15, -46))]
        for way in (-1, 1):
            f = m.face(ids, "red", out=(way, 0, 0))
            m.decal(0.5, "hull")
        part(top, (s * 42, -30, -40), first)
    for s, on in ((1, 1), (-1, 4)):                                             # the guns, on the rim
        first = len(m.faces)
        x = sorted((s * 92, s * 103))
        c = m.box(x[0], x[1], 2, 12, -24, 24, ("hull", "hull", "dark", "dark", "dark"))
        part(sides[on], c, first)
        first = len(m.faces)
        x = sorted((s * 95, s * 100))
        c = m.box(x[0], x[1], 5, 10, 25, 72, ("dark", "dark", "dark", "red", "dark"))
        part(sides[on], c, first)
    for s, on in ((1, 2), (-1, 3)):                                             # the nozzles
        first = len(m.faces)
        x = sorted((s * 28, s * 46))
        c = m.box(x[0], x[1], 0, 14, -111, -99, ("dark", "hull", "dark", "dark", "glow"), grow=3)
        m.decal(0.6, "fire")
        part(sides[on], c, first)
    return m, hull


MODEL, HULL = build()
assert len(MODEL.verts) <= 255 and len(MODEL.faces) <= 127
for _f in MODEL.faces:                  # the order of the points: clockwise on the screen, seen from outside
    _f["ids"] = list(reversed(_f["ids"]))
VERTS, FACES, PARTS = MODEL.verts, MODEL.faces, MODEL.parts

# ------------------------------------------------------------------ the projection
DIST, SIZE = 440.0, 1.42                # the eye from the middle of the craft (model units); pixels a unit there
# by i = (z >> 1) + 64 + how far (0 .. 127): 128 times the pixels a unit
PERSP = [min(255, int(round(128 * SIZE * DIST / (DIST + 2 * (i - 64) + (max(0, i - 127) ** 2) * 0.12)))) for i in range(256)]
for _f in FACES:                        # seen from outside if the normal's view z is below this
    _n, _p = _f["normal"], VERTS[_f["ids"][0]]
    _f["n"] = tuple(int(round(c * 126)) for c in _n)
    _f["thr"] = int(round(-126.0 * sum(a * b for a, b in zip(_n, _p)) / DIST))

SIN = [int(round(127 * math.sin(i * math.pi / 128))) for i in range(256)]
LIGHT = (-58, -84, -72)                 # towards the light in the view: from the left, above and the front
RECIP = [0] + [min(65535, int(round(32768.0 / dy))) for dy in range(1, 129)]
STARS = 40


def mul7(a, b):
    return s8(a * b >> 7)


def s8(v):
    v &= 255
    return v - 256 if v > 127 else v


def matrix(yaw, pitch):
    """Rows of the rotation: turn about y, then tilt about x."""
    sy, cy, sp, cp = SIN[yaw], SIN[yaw + 64 & 255], SIN[pitch], SIN[pitch + 64 & 255]
    return ((cy, 0, sy), (mul7(sp, sy), cp, mul7(sp, -cy)), (mul7(cp, -sy), sp, mul7(cp, cy)))


def dot(row, v):
    total = sum(a * b for a, b in zip(row, v))
    assert -32768 <= total < 32768 and -128 <= total >> 7 < 128, (row, v)
    return total >> 7


def transform(yaw, pitch, far):
    """The vertices: (x, y on the screen, depth), and for each face (visible, level)."""
    m = matrix(yaw, pitch)
    pts = []
    for v in VERTS:
        x, y, z = dot(m[0], v), dot(m[1], v), dot(m[2], v)
        r = PERSP[(z >> 1) + 64 + far]
        px, py = abs(x) * r >> 7, abs(y) * r >> 8
        pts.append((CX + px if x >= 0 else CX - px, CY + py if y >= 0 else CY - py, z))
    light = tuple(s8(sum(m[i][k] * LIGHT[i] for i in range(3)) >> 7) for k in range(3))
    faces = []
    for f in FACES:
        lit = dot(light, f["n"])
        faces.append((dot(m[2], f["n"]) < f["thr"], min(15, (lit if lit > 0 else 0) // 8 + AMBIENT)))
    return pts, faces


def order(pts, faces):
    """The faces from back to front: the parts on faces of the hull that look away, the hull, the others."""
    parts = sorted(range(len(PARTS)), key=lambda p: (-pts[PARTS[p][3]][2], p))
    behind = [p for p in parts if not faces[PARTS[p][2]][0]]
    before = [p for p in parts if faces[PARTS[p][2]][0]]
    out = []
    for first, end in [PARTS[p][:2] for p in behind] + [HULL] + [PARTS[p][:2] for p in before]:
        seen = False
        for i in range(first, end):
            if not FACES[i]["decal"]:
                seen = faces[i][0]
            if seen:
                out.append(i)
    return out


def spans(poly):
    """Rows of a convex polygon, clockwise on the screen: {y: (left pixel, the one after the right)}."""
    left, right = {}, {}
    for (x0, y0), (x1, y1) in zip(poly, poly[1:] + poly[:1]):
        if y0 == y1:
            continue
        side = right if y1 > y0 else left
        if y1 < y0:
            x0, y0, x1, y1 = x1, y1, x0, y0
        slope = abs(x1 - x0) * RECIP[y1 - y0] + 128 >> 8
        x = x0 * 128 + 64                       # bytes 8.8, and half a pixel
        for y in range(y0, y1):
            side[y] = (x & 0xFFFF) >> 7
            x += slope if x1 >= x0 else -slope
    return {y: (left[y], right[y]) for y in left if y in right and left[y] < right[y]}


def stars(tick):
    """(byte column, row, colour byte) of every star: three speeds."""
    out = []
    for i in range(STARS):
        speed = 1 + i % 3
        x = (i * 77 + 13 * (i >> 2) - (tick * speed >> 1)) % 256
        if x < COLS:
            out.append((x, (i * 53 + 7) % 128, (DGREY, GREY, WHITE)[i % 3] << (4 if i & 4 else 0)))
    return out


def picture(yaw, pitch, far, tick):
    img = [[0] * W for _ in range(H)]
    for col, y, value in stars(tick):
        img[y][2 * col], img[y][2 * col + 1] = value & 15, value >> 4
    pts, faces = transform(yaw, pitch, far)
    for i in order(pts, faces):
        f = FACES[i]
        a, b = MATERIALS[f["mat"]][faces[i][1]]
        for y, (l, r) in spans([pts[k][:2] for k in f["ids"]]).items():
            row = img[y]
            for x in range(l, r):
                row[x] = b if x + y & 1 else a
    return img


def angles(tick):
    """The flight: (yaw, pitch, how far) at a tick."""
    far = max(0, 120 - tick)
    return tick & 255, SIN[(tick * 3 >> 2) & 255] * 40 >> 8 & 255, far


def write_png(path, images, scale=2):
    """The images one under another, as the screen shows them: a pixel two lines high."""
    lines = []
    for img in images:
        for row in img:
            lines += [b"".join(bytes(PALETTE[v]) * scale for v in row)] * (2 * scale)
        lines += [bytes((64, 64, 64)) * (W * scale)] * 4

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    raw = b"".join(b"\0" + line for line in lines)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W * scale, len(lines), 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    pts = [p for t in range(0, 1024) for p in transform(*angles(t))[0]]
    print("%d vertices, %d faces, %d parts; x %d .. %d, y %d .. %d" % (
        len(VERTS), len(FACES), len(PARTS), min(p[0] for p in pts), max(p[0] for p in pts),
        min(p[1] for p in pts), max(p[1] for p in pts)))
    ticks = [int(a) for a in sys.argv[2:]] or [150, 200, 260, 330]
    for t in ticks:
        p, f = transform(*angles(t))
        todo = order(p, f)
        rows = [spans([p[k][:2] for k in FACES[i]["ids"]]) for i in todo]
        print("tick %d %s: %d faces drawn, %d spans, %d pixels" % (
            t, angles(t), len(todo), sum(len(r) for r in rows), sum(b - a for r in rows for a, b in r.values())))
    write_png(sys.argv[1], [picture(*angles(t), t) for t in ticks], 1)


if __name__ == "__main__":
    main()
