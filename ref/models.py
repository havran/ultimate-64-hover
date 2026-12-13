"""Models of the viewer (ship.asm -D VIEWER=1): Oolite .dat files and Jastrab.

The .dat files in models/oolite/ are artwork of the Oolite project, see
models/oolite/ATTRIBUTION.md. Here they are converted to our format: signed byte
coordinates scaled to a common size, coplanar triangles merged into polygons,
vertices of a face ordered so that a visible face runs clockwise on screen.
Only convex models are used: back face culling is then all the hidden surface
removal they need.
"""
import math
import os

import raster as R
import scene as S

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RADIUS = 110            # longest vertex vector; the rotated coordinates must fit a byte
MAXPOLY = 8
NAMELEN = 12

NAMES = ["cobra3", "cobra1", "adder", "anaconda", "asp", "boa2", "constrictor", "ferdelance",
         "gecko", "mamba", "moray", "python", "shuttle", "sidewinder", "thargoid", "thargon",
         "transporter", "viper", "viperi", "worm"]

# Ship 0 of the viewer: fixed in the middle, turning. The added ships (keys + and -)
# fly the paths of the ship scene behind it, pulled closer where these bigger models
# would leave the depth range.
VIEW_POS = (0, 0, 330)
VIEW_START = (12, 20, 0)
VIEW_STEP = (1, 2, 1)
FARTHEST = S.ZMAX - RADIUS - 3
VIEW_OBJECTS = [dict(base=VIEW_POS, amp=(0, 0, 0), rate=(0, 0, 0), phase=(0, 0, 0),
                     start=VIEW_START, step=VIEW_STEP)]
VIEW_OBJECTS += [dict(o, base=(o["base"][0], o["base"][1], min(o["base"][2], FARTHEST - o["amp"][2])))
                 for o in S.OBJECTS[1:]]
MAXSHIPS = len(VIEW_OBJECTS)

# 3x5 glyphs of the model names (digits are R.FONT)
LETTERS = {
    "A": "010101111101101", "B": "110101110101110", "C": "011100100100011", "D": "110101101101110",
    "E": "111100110100111", "F": "111100110100100", "G": "011100101101011", "H": "101101111101101",
    "I": "111010010010111", "J": "001001001101010", "K": "101101110101101", "L": "100100100100111",
    "M": "101111111101101", "N": "110101101101101", "O": "010101101101010", "P": "110101110100100",
    "Q": "010101101110011", "R": "110101110101101", "S": "011100010001110", "T": "111010010010010",
    "U": "101101101101111", "V": "101101101101010", "W": "101101111111101", "X": "101101010101101",
    "Y": "101101010010010", "Z": "111001010100111",
}
CHARS = " " + "".join(sorted(LETTERS)) + "0123456789"
GLYPHS = ["0" * 15] + [LETTERS[c] for c in sorted(LETTERS)] + list(R.FONT[:10])


def parse(path):
    """Vertices and faces (vertex id lists) of an Oolite .dat file."""
    verts, faces, section = [], [], None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            words = line.split("//")[0].split("#")[0].replace(",", " ").split()
            if not words:
                continue
            if words[0] in ("VERTEX", "FACES", "TEXTURES", "NAMES", "NORMALS", "TANGENTS", "END"):
                section = words[0]
            elif section == "VERTEX":
                verts.append(tuple(float(w) for w in words[:3]))
            elif section == "FACES":
                faces.append([int(w) for w in words[7:7 + int(words[6])]])
    return verts, faces


def _newell(points, ring):
    n = [0, 0, 0]
    for i, a in enumerate(ring):
        p, q = points[a], points[ring[(i + 1) % len(ring)]]
        for k in range(3):
            n[k] += (p[(k + 1) % 3] - q[(k + 1) % 3]) * (p[(k + 2) % 3] + q[(k + 2) % 3])
    return tuple(n)


def _outward(normal, points, ids, centre):
    middle = [sum(points[i][k] for i in ids) / len(ids) for k in range(3)]
    if S._dot(normal, S._sub(middle, centre)) < 0:
        return tuple(-c for c in normal)
    return normal


def _best_start(points, ring):
    """Rotate the ring so its first three vertices span the largest triangle:
    the engine decides the visibility of the face from those three."""
    def area(i):
        a, b, c = (points[ring[(i + k) % len(ring)]] for k in range(3))
        n = S._cross(S._sub(b, a), S._sub(c, a))
        return S._dot(n, n)

    i = max(range(len(ring)), key=area)
    return tuple(ring[i:] + ring[:i])


def convert(verts, faces):
    """(vertices, faces) as scene.py uses them: faces = (ids, normal, None, 0)."""
    # y points down here; centre on the bounding box
    lo = [min(v[k] for v in verts) for k in range(3)]
    hi = [max(v[k] for v in verts) for k in range(3)]
    mid = [(lo[k] + hi[k]) / 2 for k in range(3)]
    pts = [(v[0] - mid[0], -(v[1] - mid[1]), v[2] - mid[2]) for v in verts]
    scale = RADIUS / max(math.sqrt(S._dot(p, p)) for p in pts)

    quantized, remap = [], []
    for p in pts:
        q = tuple(int(round(c * scale)) for c in p)
        if q not in quantized:
            quantized.append(q)
        remap.append(quantized.index(q))
    centre = [sum(p[k] for p in quantized) / len(quantized) for k in range(3)]

    # group triangles that lie in one plane (judged on the unrounded model)
    size = max(hi[k] - lo[k] for k in range(3))
    pcentre = [sum(p[k] for p in pts) / len(pts) for k in range(3)]
    groups = []                     # [unit normal, a point, vertex ids]
    for face in faces:
        n = _newell(pts, face)
        length = math.sqrt(S._dot(n, n))
        if length < 1e-9:
            continue
        n = tuple(c / length for c in _outward(n, pts, face, pcentre))
        for g in groups:
            if S._dot(n, g[0]) > 0.9995 and abs(S._dot(g[0], S._sub(pts[face[0]], g[1]))) < 0.005 * size:
                g[2].update(remap[i] for i in face)
                break
        else:
            groups.append([n, pts[face[0]], {remap[i] for i in face}])

    used = sorted({i for g in groups for i in g[2]})
    points = [quantized[i] for i in used]
    out = []
    for normal, _, ids in groups:
        ids = [used.index(i) for i in sorted(ids)]
        if len(ids) < 3:
            continue
        ring = list(S._order(points, ids, normal))
        newell = _newell(points, ring)
        if newell == (0, 0, 0):
            continue
        unit = S._unit127(_outward(newell, points, ring, centre))
        ring = list(_best_start(points, ring))
        while len(ring) > MAXPOLY:              # split big faces into a fan
            out.append((tuple(ring[:MAXPOLY]), unit, None, 0))
            ring = [ring[0]] + ring[MAXPOLY - 1:]
        out.append((tuple(ring), unit, None, 0))
    return points, out


def check(name, verts, faces):
    """Closed surface, convex enough, everything within byte range."""
    edges = {}
    for ids, _, parent, _ in faces:
        if parent is None:
            for i, a in enumerate(ids):
                b = ids[(i + 1) % len(ids)]
                edges[(a, b)] = edges.get((a, b), 0) + 1
    open_edges = [e for e, n in edges.items() if n != 1 or edges.get((e[1], e[0])) != 1]
    bulge = 0.0
    for ids, _, parent, _ in faces:
        if parent is not None:
            continue
        n = _newell(verts, ids)
        n = _outward(n, verts, ids, [sum(v[k] for v in verts) / len(verts) for k in range(3)])
        length = math.sqrt(S._dot(n, n))
        bulge = max(bulge, max(S._dot(n, S._sub(v, verts[ids[0]])) / length for v in verts))
    assert all(S._dot(v, v) <= 127 * 127 for v in verts), name + ": vertex out of range"
    return len(open_edges), bulge


def load_all():
    models = []
    for name in NAMES:
        path = os.path.join(ROOT, "models", "oolite", name + "_redux.dat")
        models.append((name, *convert(*parse(path))))
    models.append(("jastrab", S.VERTS, S.FACES))
    return models


MODELS = load_all()


def ramp(m):
    return S.RAMPS[m % len(S.RAMPS)]


def draw_name(img, name):
    """The model name in a black box, top left, color 3."""
    text = name.upper().ljust(NAMELEN)[:NAMELEN]
    for c, char in enumerate(text):
        glyph = GLYPHS[CHARS.index(char)]
        for row in range(5):
            for x in range(4):
                img[1 + row][4 * c + x] = 3 if x < 3 and glyph[row * 3 + x] == "1" else 0


def poses(n, t):
    return [S.state(i, t, VIEW_OBJECTS) for i in range(n)]


def draw_order(n, t):
    """Ships far to near, as the engine sorts them."""
    p = poses(n, t)
    return sorted(range(n), key=lambda i: (-p[i][1][2], i))


def view(m, t, n=1):
    """Logical image, polygon count and colour cells: model m selected, n ships, frame t.

    Ship i shows model m + i.
    """
    order = draw_order(n, t)
    p = poses(n, t)
    shown = [(m + i) % len(MODELS) for i in order]
    img, polygons, cells = S.render([p[i] for i in order], models=[MODELS[k][1:] for k in shown],
                                    ramps=[ramp(k) for k in shown])
    draw_name(img, MODELS[m][0])
    return img, polygons, cells
