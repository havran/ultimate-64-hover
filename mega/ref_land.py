"""Reference of the landscape with the hovercraft in 320 x 144 hires pixels, 16 colours.

The world and the drawing order are ref/lander.py's (view "d": 12 x 12 tiles, CY = 5) with every
screen offset in hires pixels: twice as many, rounded once. The craft is ref/lander_ship.py's model,
drawn as polygons into the same picture (no sprites): after the tile row that holds the nearest
point of its shadow, so nearer land covers it. It flies as ref/lander_fly.py's (thrust, gravity,
drag, landing on the pad, crashing, fuel), without the objects, shots, exhaust and score. A line at
the top left shows the fuel.

    python mega\\ref_land.py            writes mega/ref_land.png (a few frames) and prints the load
"""
import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "ref"))
import lander as L  # noqa: E402
import lander_fly as F  # noqa: E402
import lander_ship as SH  # noqa: E402

F.OB.ENABLED = False                # no objects in this landscape: nothing to fly into but the ground
# Sideways the craft flies as briskly as the joystick camera before it (lander.py): the velocities
# lose 1/16 of themselves a frame (they settle in a third of a second) and move the craft seven times
# their value; a landing still wants them small.
SIDE_DRAGSH, SIDE_STEP = 4, 7
F.LAND_VH = 150

R = L.R
W, H = 320, 144            # 8 rows less than wide.asm: 2 KB more for the program
L.TILESX, L.TILESZ, L.CY, L.CAMH, L.FOGROWS = 12, 12, 5, 170, 2
L.COLUMNS = list(range(6)) + list(range(11, 5, -1))
CX, CY = 160, 2 * L.CY

# dark to light, VIC colour numbers
RAMPS = {
    "land": (9, 5, 13, 7),              # brown, green, light green, yellow
    "sea": (6, 14, 3),                  # blue, light blue, cyan
    "pad": (11, 12, 15, 1),             # greys
    "craft": (11, 12, 15, 1),
    "glass": (6, 14, 3),
}
CLASS = {L.LAND: "land", L.SEA: "sea", L.PAD: "pad"}
SEA_UP = 4                          # the sea's levels this much up its ramp: blue, not black
BLACK = 0
GLASS_LEVEL = 6                     # windows and nozzles
TICKS = 2                           # video frames (ticks of the world) a picture
FUEL_Y, FUEL_X, FUEL_H, FUEL_SH = 3, 4, 3, 7        # the fuel line: top row, left, rows, fuel >> SH pixels
FUEL_LEVEL = 12                     # yellow (the land's ramp)


def pair(ramp, level):
    """The two colours of a level (0 .. 12) in a ramp; level 0 and the darkest fog are black."""
    colours = (BLACK,) + RAMPS[ramp]
    steps = 2 * (len(colours) - 1)                  # half steps are checkerboards
    q = (min(level, 12) * steps + 6) // 12
    return colours[q // 2], colours[(q + 1) // 2]


def corners(camx, camz, camh):
    """Screen x and y of the corners in hires pixels, row 0 nearest."""
    tx, tz = camx >> 8, camz >> 8
    fx, fz = (camx & 255) * L.T >> 8, (camz & 255) * L.T >> 8
    sx, sy = [], []
    for k in range(L.TILESZ + 1):
        r = L.RECIPZ[L.ZNEAR + k * L.T - fz]
        row = L.HMAP[(tz + k) & L.MASK]
        acc = CX * 128 - (L.TILESX // 2 * L.T + fx) * r
        for c in range(L.TILESX + 1):
            h = row[(tx - L.TILESX // 2 + c) & L.MASK]
            sx.append(acc >> 7)
            sy.append(CY + ((camh - h) * r >> 7))
            acc += L.T * r
    return sx, sy


def shadow(camx, camz, camh, cols):
    """The shadow's screen points and the tile row after which shadow and craft are drawn."""
    pts, near = [], 127
    for v in SH.SHADOW_VERTS:
        rx, _, rz = SH.rotate(cols, v)
        x, z8 = rx >> 1, rz >> 1
        r = SH.recip(z8)
        g = SH.ground(camx, camz, x, SH.SHIPZ + z8)
        off = abs(x * 2) * r >> 8                                   # as R.project, one bit more
        pts.append((CX + (-off if x < 0 else off), CY + ((camh - g) * r >> 7)))
        near = min(near, z8)
    fz = (camz & 255) * L.T >> 8
    return pts, (SH.SHIPZ - L.ZNEAR + near + fz) >> 5


def craft(cols, below):
    """The visible faces of the craft as (points, ramp, level), in the model's order."""
    light = [R.dot3(cols[j], R.LIGHT) for j in range(3)]
    rb = min(below, SH.RBMAX)       # seen from no steeper than this: further down it only moves down
    down = (below * SH.R0 >> 7) - (rb * SH.R0 >> 7)
    pts = []
    for v in SH.VERTS:
        rx, ry, rz = SH.rotate(cols, v)
        r = SH.recip(rz >> 1)
        x = abs(rx) * r >> 8
        assert 0 <= 2 * rb + ry < 256
        pts.append((CX + (-x if rx < 0 else x), CY + ((2 * rb + ry) * r >> 8) + down))
    faces = []
    for ids, normal, fixed in SH.FACES:
        p = [pts[i] for i in ids]
        (ax, ay), (bx, by), (qx, qy) = p
        if (bx - ax) * (qy - ay) - (by - ay) * (qx - ax) > 0:
            if fixed:                                               # windows in front, nozzles behind
                faces.append((p, "glass", GLASS_LEVEL))
            else:
                faces.append((p, "craft", max(3, R.SHADE[R.dot3(normal, light) & 255])))
    return faces


def polygons(camx, camz, camh, yaw, tilt, below):
    """Everything of a picture in drawing order: (points, ramp, level)."""
    sx, sy = corners(camx, camz, camh)
    cols = SH.matrix(yaw, tilt)
    shade, row = shadow(camx, camz, camh, cols)
    tx, tz = camx >> 8, camz >> 8
    fz = (camz & 255) * L.T >> 8
    n = L.TILESX + 1
    for k in range(L.TILESZ - 1, -1, -1):
        tiles = L.TMAP[(tz + k) & L.MASK]
        q = L.fog_step(k, fz)
        for c in L.COLUMNS:
            tile = tiles[(tx - L.TILESX // 2 + c) & L.MASK]
            fl = k * n + c
            ids = (fl, fl + n, fl + n + 1, fl + 1)
            for part in L.split(ids, sy):
                level = tile & 15
                if tile >> 4 == L.SEA:
                    level += SEA_UP
                yield [(sx[i], sy[i]) for i in part], CLASS[tile >> 4], L.fogged(level, q)
        if k == row:
            for tri in ((0, 1, 2), (0, 2, 3)):
                yield [shade[i] for i in tri], "craft", 0
            yield from craft(cols, below)


def start():
    """Standing on the pad with a full tank."""
    return {"x": F.STARTX << 8, "z": F.STARTZ << 8, "alt": F.STARTALT, "vx": 0, "vz": 0, "vy": 0,
            "yaw": 0, "tilt": 0, "mode": F.LANDED, "timer": 0, "fuel": F.FUEL_MAX, "score": 0, "armed": 0}


def engine(s, joy):
    """One frame of the velocities and the position (lander_fly._engine with the sideways tuning)."""
    x1, _, z1 = SH.matrix(s["yaw"], s["tilt"])[1]       # the craft's "down"
    fire = joy & L.JOY_FIRE
    if s["fuel"] > 0:                           # an empty tank: no thrust at all
        burn = 0
        if fire or s["mode"] == F.FLYING:       # standing on the ground, tilting does not slide
            s["vx"] += (-x1 * F.THRUST_SIDE) >> 6
            s["vz"] += (-z1 * F.THRUST_SIDE) >> 6
            if joy & 15:
                burn = F.SIDE_BURN
        if fire:
            s["vy"] += F.THRUST_UP
            burn += F.FUEL_BURN
        s["fuel"] = max(0, s["fuel"] - burn)
    s["vy"] -= F.GRAVITY
    for k, sh in (("vx", SIDE_DRAGSH), ("vz", SIDE_DRAGSH), ("vy", F.DRAGSH)):
        assert -(128 << sh) <= s[k] < 128 << sh         # the 6502 takes v >> sh from one byte
        s[k] -= s[k] >> sh
    s["x"] = (s["x"] + SIDE_STEP * s["vx"]) & 0xFFFFFF
    s["z"] = (s["z"] + SIDE_STEP * s["vz"]) & 0xFFFFFF
    s["alt"] += s["vy"]
    if s["alt"] >= F.ALT_MAX * 256:
        s["alt"], s["vy"] = F.ALT_MAX * 256, 0
    assert s["alt"] >= 0


def tick(state, joy):
    """One video frame of flying (ref/lander_fly.py fly_step without shots and exhaust)."""
    s = dict(state)
    if s["mode"] == F.CRASHED:
        s["timer"] -= 1
        if s["timer"] == 0:
            s = start()                         # try again from the pad, with a full tank
        else:
            s["yaw"] = (s["yaw"] + 16) & 255    # tumble
    else:
        F._steer(s, joy)
        engine(s, joy)
    F._contact(s)
    return s


def advance(state, joy):
    """The state after one picture with the joystick bits joy (1 = pressed)."""
    for _ in range(TICKS):
        state = tick(state, joy)
    return state


def picture(state, stats=None):
    """The picture of a state."""
    camh, below = F.view(state)
    return render(F.cam_x(state), F.cam_z(state), camh, state["yaw"], state["tilt"], below=below,
                  fuel=state["fuel"], stats=stats)


def spans_of(pts):
    """(row, left, right) of a polygon as mega/tri.asm computes them: the vertices run clockwise on
    screen, edges going down bound it on the right, edges going up on the left, and an edge is walked
    from its top end with x in 1/128 pixel (x + 1/2 at the top row, the slope truncated toward zero)."""
    ys = [y for _, y in pts]
    top, bottom = max(0, min(ys)), min(H, max(ys))
    if top >= bottom:
        return []
    left, right = [W] * H, [0] * H
    for i, (x0, y0) in enumerate(pts):
        x1, y1 = pts[(i + 1) % len(pts)]
        if y0 == y1:
            continue
        side = right if y1 > y0 else left
        if y0 > y1:
            x0, y0, x1, y1 = x1, y1, x0, y0
        slope = (abs(x1 - x0) << 7) // (y1 - y0)
        if x1 < x0:
            slope = -slope
        for y in range(max(y0, 0), min(y1, H)):
            side[y] = max(0, min(W, (x0 * 128 + 64 + slope * (y - y0)) >> 7))
    return [(y, left[y], right[y]) for y in range(top, bottom) if left[y] < right[y]]


def fuel_line(fuel):
    """The fuel left as a polygon, nothing when the line has no length."""
    w = fuel >> FUEL_SH
    if not w:
        return []
    x, y = FUEL_X, FUEL_Y
    return [([(x, y), (x + w, y), (x + w, y + FUEL_H), (x, y + FUEL_H)], "land", FUEL_LEVEL)]


def render(camx, camz, camh=L.CAMH, yaw=0, tilt=0, below=SH.BELOW, fuel=0, stats=None):
    img = [[BLACK] * W for _ in range(H)]
    records = [0] * H
    for pts, ramp, level in list(polygons(camx, camz, camh, yaw, tilt, below)) + fuel_line(fuel):
        colours = pair(ramp, level)
        spans = spans_of(pts)
        for y, left, right in spans:
            img[y][left:right] = [colours[(x + y) & 1] for x in range(left, right)]
            records[y] += 1
        if stats is not None:
            stats["polygons"] += 1
            stats["rows"] += len(spans)
            stats["bytes"] += sum(((b + 1) >> 1) - (a >> 1) for _, a, b in spans)
    if stats is not None:
        stats["records"] = max(records)
    return img


# VICE's "pepto" palette, for the preview only
PALETTE = [(0, 0, 0), (255, 255, 255), (104, 55, 43), (112, 164, 178), (111, 61, 134), (88, 141, 67),
           (53, 40, 121), (184, 199, 111), (111, 79, 37), (67, 57, 0), (154, 103, 89), (68, 68, 68),
           (108, 108, 108), (154, 210, 132), (108, 94, 181), (149, 149, 149)]


def write_png(path, images, scale=2):
    """The images one under another, a grey line between them."""
    lines = []
    for img in images:
        for row in img:
            line = b"".join(bytes(PALETTE[v]) * scale for v in row)
            lines += [line] * scale
        lines += [bytes((64, 64, 64)) * (W * scale)] * 4

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    raw = b"".join(b"\0" + line for line in lines)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", W * scale, len(lines), 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def main():
    images = []
    for t, yaw, tilt in ((112, 0, 0), (40, 40, 16), (200, 200, 16)):
        images.append(render(*L.path(t), yaw=yaw, tilt=tilt))
    write_png(os.path.join(HERE, "ref_land.png"), images)
    worst = {}
    for t in range(0, 256, 2):
        stats = dict(polygons=0, rows=0, bytes=0, records=0)
        render(*L.path(t), yaw=t, tilt=16, stats=stats)
        for k, v in stats.items():
            worst[k] = max(worst.get(k, 0), v)
    print("worst of 128 frames of the path:", worst)


if __name__ == "__main__":
    main()


def H_buffer(img):
    """The bytes of the picture as mega/land.asm holds it: two pixels a byte, the left one low."""
    return [bytes(row[x] | row[x + 1] << 4 for x in range(0, W, 2)) for row in img]
