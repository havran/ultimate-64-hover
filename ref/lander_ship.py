"""Reference for the player's craft over the landscape (stage 2). lander.asm with
CRAFT=1 (craft.asm) must match it bit for bit.

Own low poly design ("beetle": a hexagonal disc with a dome, two cockpit windows in
front and two small nozzles at the back). It is drawn at run time into four
multicolor sprites (2 x 2, a canvas of 24 x 42 sprite pixels: a sprite pixel is as
wide as a bitmap pixel and half as high), so it keeps the landscape's colours.

The craft stays at one place on the screen: it is BELOW under the camera, SHIPZ away,
and the camera follows it. Its shadow is a black quad on the ground, in the bitmap,
drawn after the tile row that holds its nearest point. Orientation: tilt the nose
down (about x), then turn to the heading (about y), so a later thrust along the
craft's own "up" pushes where it is tilted.
"""
import os

import lander as L
import lander_objects as OB
import scene as S

R = L.R

SHIPZ = 232                     # camera depth of the craft
BELOW = 55                      # the craft is this far under the camera
MINALT = 12                     # the camera rises so that the craft clears the ground
SCALE = 0.875                   # design below -> model units (2 per world unit)
SHADOW = 0.75                   # shadow outline relative to the hull
YSTEP, TSTEP, TILTMAX = 8, 2, 16        # turn and tilt per frame, tilt while flying
SPRW, SPRH = 24, 42             # canvas in sprite pixels
PLUME_DY = 14                   # the exhaust canvas (lander_plume) is this many lines below the craft's
CROWS = 22 + PLUME_DY // 2      # bitmap rows the two canvases can cover (42 lines each, either parity)
CCOL0 = L.CX - SPRW // 2        # first bitmap column under the canvas
# sprite colours: canvas value 1, 2, 3 = %01 ($d025), %10 ($d027..), %11 ($d026)
WHITE, LIGHT_GREY, DARK_GREY = 1, 2, 3
SPRITE_COLOURS = {WHITE: L.WHITE, LIGHT_GREY: L.LGREY, DARK_GREY: L.DGREY}

# x right, y down, z forward (nose)
POINTS = [
    (0, 4, 64),                                         # nose
    (-48, 4, 22), (48, 4, 22),                          # shoulders
    (-54, 6, -38), (54, 6, -38),                        # hips
    (0, 4, -64),                                        # tail
    (0, -28, -10),                                      # dome
    (0, 22, -10),                                       # belly
]
# (three points of the hull face the decal lies on, size relative to it)
DECALS = [((6, 0, 1), 0.55), ((6, 0, 2), 0.55),         # windows
          ((6, 3, 5), 0.3), ((6, 4, 5), 0.3)]           # nozzles
OUTLINE = (0, 4, 5, 3)          # shadow: nose, right, tail, left (clockwise from above)


def _scaled(p, k):
    return tuple(int(round(c * k)) for c in p)


def _model():
    points = [_scaled(p, SCALE) for p in POINTS]
    hull = S._hull(points)
    assert {i for ids, _ in hull for i in ids} == set(range(len(points))), "a point is inside the hull"
    assert all(len(ids) == 3 for ids, _ in hull), "triangles only"
    verts = list(points)
    faces = [(ids, normal, 0) for ids, normal in hull]  # 0: lit
    for on, size in DECALS:
        found = [(ids, normal) for ids, normal in hull if set(on) <= set(ids)]
        assert len(found) == 1, on
        ids, normal = found[0]
        centre = [sum(points[i][k] for i in ids) / 3.0 for k in range(3)]
        new = list(range(len(verts), len(verts) + 3))
        verts.extend(tuple(int(round(centre[k] + size * (points[i][k] - centre[k]))) for k in range(3))
                     for i in ids)
        faces.append((S._order(verts, new, normal), normal, DARK_GREY))
    shadow = [_scaled(points[i], SHADOW) for i in OUTLINE]
    return verts, faces, shadow


VERTS, FACES, SHADOW_VERTS = _model()
NVERT, NFACE = len(VERTS), len(FACES)


# ---------------------------------------------------------------- orientation
def matrix(yaw, tilt):
    """Columns of the rotation: nose down by tilt, then turn right by yaw."""
    cols = [[127, 0, 0], [0, 127, 0], [0, 0, 127]]
    for col in cols:
        col[2], col[1] = R.rot2(col[2], col[1], tilt & 255)       # nose towards +y (down)
        col[0], col[2] = R.rot2(col[0], col[2], -yaw & 255)       # nose towards +x (right)
    return cols


def rotate(cols, v):
    out = [R.dot3([cols[j][i] for j in range(3)], v) for i in range(3)]
    assert all(abs(sum(cols[j][i] * v[j] for j in range(3))) < 128 * 128 for i in range(3))
    return out


def _direction(joy):
    """Heading wanted by the joystick bits, None = none."""
    if joy & L.JOY_FIRE:                                # fire + up/down is the height
        joy &= ~(L.JOY_UP | L.JOY_DOWN)
    dz = bool(joy & L.JOY_UP) - bool(joy & L.JOY_DOWN)
    dx = bool(joy & L.JOY_RIGHT) - bool(joy & L.JOY_LEFT)
    return {(1, 0): 0, (1, 1): 32, (0, 1): 64, (-1, 1): 96, (-1, 0): 128,
            (-1, -1): 160, (0, -1): 192, (1, -1): 224}.get((dz, dx))


DIRECTIONS = [_direction(j) for j in range(32)]


def craft_start():
    cam = L.camera_start()
    cam.update(yaw=0, tilt=0)
    return cam


def craft_step(cam, joy):
    """Camera (L.camera_step) and craft after one frame: the craft turns towards the
    direction of the joystick the short way and tilts its nose down while pushed."""
    c = L.camera_step(cam, joy)
    want = DIRECTIONS[joy & 31]
    if want is not None:
        diff = (want - c["yaw"]) & 255
        if diff:
            step = min(YSTEP, diff) if diff <= 128 else -min(YSTEP, 256 - diff)
            c["yaw"] = (c["yaw"] + step) & 255
    goal = TILTMAX if want is not None else 0
    c["tilt"] += max(-TSTEP, min(TSTEP, goal - c["tilt"]))
    return c


# ---------------------------------------------------------------- ground and camera
def _lerp(a, b, f):
    return a + ((b - a) * f >> 5) if b >= a else a - ((a - b) * f >> 5)


def ground(camx, camz, x, z):
    """Height of the ground (bilinear) under camera coordinates x, z."""
    wx = (camx >> 8) * L.T + ((camx & 255) * L.T >> 8) + x
    wz = (camz >> 8) * L.T + ((camz & 255) * L.T >> 8) + z - L.ZNEAR
    ix, iz, fx, fz = wx // L.T, wz // L.T, wx % L.T, wz % L.T
    h = lambda a, b: L.HMAP[b & L.MASK][a & L.MASK]
    front = _lerp(h(ix, iz), h(ix + 1, iz), fx)
    back = _lerp(h(ix, iz + 1), h(ix + 1, iz + 1), fx)
    return _lerp(front, back, fz)


def view_height(cam):
    """Camera height used for drawing: the user's, raised over high ground."""
    return max(cam["h"], ground(cam["x"], cam["z"], 0, SHIPZ) + BELOW + MINALT)


# ---------------------------------------------------------------- shadow
def recip(z8):
    """1/z at depth SHIPZ + z8 (z8 = rotated z >> 1)."""
    return L.RECIPZ[SHIPZ + z8]


def shadow(camx, camz, camh, cols):
    """Screen points of the shadow quad and the tile row after which it is drawn."""
    pts, near = [], 127
    for v in SHADOW_VERTS:
        rx, _, rz = rotate(cols, v)
        x, z8 = rx >> 1, rz >> 1
        r = recip(z8)
        g = ground(camx, camz, x, SHIPZ + z8)
        assert 0 <= camh - g < 256
        pts.append((L.CX + R.project(x, r), L.CY + ((camh - g) * r >> 8)))
        near = min(near, z8)
    fz = (camz & 255) * L.T >> 8
    row = SHIPZ - L.ZNEAR + near + fz
    assert 0 <= row < 256
    return pts, row >> 5


OBJECTS = OB.ENABLED                                        # stage 5, as -D OBJECTS in lander.asm


cover = None                    # see render_world()
shot_cover = {}                 # see render_world()


def render_world(camx, camz, camh, yaw, tilt, objects=None, below=None, shots=()):
    """Logical image and class of every pixel: landscape, objects and the craft's shadow.

    With below (how far the craft is under the camera) the module variable `cover` is set:
    cover[i][x] is True where something nearer than the craft was drawn over the bitmap pixel
    (row r0 + i, column CCOL0 + x), r0 = (sprite_y(below) - 50) >> 1, i.e. over the part of the
    screen the craft's canvas is on. "Nearer" = drawn after the tile row of the shadow. The
    sprite is cut away there (sprite_canvas(..., cover))."""
    global cover, shot_cover
    pts, row = shadow(camx, camz, camh, matrix(yaw, tilt))
    cover = None
    shot_cover = {slot: [[False] * 4 for _ in range(4)] for slot, _, _, _ in shots}
    craft_on, active = [False], []
    if below is not None:
        top = sprite_y(below) - 50              # may be negative: the canvas starts above the bitmap
        r0 = top >> 1
        cover = [[False] * SPRW for _ in range(CROWS)]

        def collect(y, left, right):
            if 0 <= y - r0 < CROWS:
                for x in range(max(left, CCOL0), min(right, CCOL0 + SPRW)):
                    cover[y - r0][x - CCOL0] = True

    def span(y, left, right):
        if craft_on[0]:
            collect(y, left, right)
        for slot, sx, sy in active:             # the 4 x 4 pixels a shot sits on (sx - 2 .. sx + 1, sy - 2 .. sy + 1)
            if 0 <= y - sy + 2 < 4:
                for x in range(max(left, sx - 2), min(right, sx + 2)):
                    shot_cover[slot][y - sy + 2][x - sx + 2] = True

    def after_row(k, img, owner):
        draw_shadow(k, img, owner)
        for slot, sx, sy, srow in shots:        # everything drawn from now on is nearer than the shot
            if srow == k:                       # (the shadow of this row is not: the 6502 starts after it)
                active.append((slot, sx, sy))
                S.on_span = span

    def draw_shadow(k, img, owner):
        if k != row:
            return
        keep = [list(r.cls) for r in img]
        for tri in ((pts[0], pts[1], pts[2]), (pts[0], pts[2], pts[3])):
            S.draw_poly(img, list(tri), 0, bottom=L.view_bottom())
        for r, cls in zip(img, keep):                   # black pixels keep the cell colours
            r.cls[:] = cls
        if below is not None:
            craft_on[0] = True                          # everything drawn from now on is nearer
            S.on_span = span

    hook = None
    if OBJECTS if objects is None else objects:
        sx, sy = L.corners(camx, camz, camh)
        hook = OB.after_tile(camx, camz, sx, sy)
    try:
        img, cls, _ = L.render_at(camx, camz, camh, after_row=after_row, after_tile=hook)
    finally:
        S.on_span = None
    return img, cls


def render_land(cam):
    """render_world() for the joystick camera (stage 2): image, classes, camera height."""
    camh = view_height(cam)
    img, cls = render_world(cam["x"], cam["z"], camh, cam["yaw"], cam["tilt"])
    return img, cls, camh


# ---------------------------------------------------------------- sprites
# The craft may be seen from BELOW .. RBMAX above (nearer the ground it moves down on
# the screen; beyond RBMAX the picture keeps the angle of RBMAX). CVY is the canvas row
# of a point at the height of the centre and the centre's depth.
RBMAX = 100
R0 = L.RECIPZ[SHIPZ]


def centre_line(below):
    """Screen line of the craft's centre, below the line of the projection centre."""
    return below * R0 >> 7


def canvas_points(cols, below=BELOW):
    """Vertices as (x, y): canvas column and line relative to canvas row CVY."""
    rb = min(below, RBMAX)
    base = 2 * rb * R0 >> 8
    out = []
    for v in VERTS:
        rx, ry, rz = rotate(cols, v)
        r = recip(rz >> 1)
        x = abs(rx) * r >> 9
        y = 2 * rb + ry
        assert 0 <= y < 256
        out.append((SPRW // 2 + (-x if rx < 0 else x), (y * r >> 8) - base))
    return out


def _extent():
    """Extent of canvas_points() over all headings, tilts and view angles."""
    bases = [(below, 2 * below * R0 >> 8) for below in range(BELOW, RBMAX + 1)]
    xs, ys = set(), set()
    seen = set()
    for yaw in range(256):
        for tilt in range(TILTMAX + 1):
            cols = matrix(yaw, tilt)
            for v in VERTS:
                p = tuple(rotate(cols, v))
                if p in seen:
                    continue
                seen.add(p)
                rx, ry, rz = p
                r = recip(rz >> 1)
                x = abs(rx) * r >> 9
                xs.add(SPRW // 2 + (-x if rx < 0 else x))
                ys.update(((2 * below + ry) * r >> 8) - base for below, base in bases)
    return min(xs), max(xs), min(ys), max(ys)


_X0, _X1, _Y0, _Y1 = _extent()
assert 0 <= _X0 and _X1 <= SPRW, ("too wide for two sprites", _X0, _X1)
assert _Y1 - _Y0 <= SPRH, ("too high for two sprites", _Y0, _Y1)
CVY = -_Y0 + (SPRH - (_Y1 - _Y0)) // 2


def pattern_class(dot):
    """Canvas value of a lit face from n . l (signed byte)."""
    shade = R.SHADE[dot & 255]
    return WHITE if shade >= 8 else LIGHT_GREY if shade >= 5 else DARK_GREY


def _triangle(canvas, p, value):
    left, right = [0] * SPRH, [0] * SPRH
    for (ax, ay), (bx, by) in ((p[0], p[1]), (p[1], p[2]), (p[2], p[0])):
        if ay == by:
            continue
        side, (tx, ty), (ux, uy) = (right, (ax, ay), (bx, by)) if by > ay else (left, (bx, by), (ax, ay))
        slope = (abs(ux - tx) << 8) // (uy - ty)
        if ux < tx:
            slope = -slope
        acc = (tx << 8) + 128
        for y in range(ty, uy):
            side[y] = acc >> 8
            acc += slope
    ys = [y for _, y in p]
    for y in range(min(ys), max(ys)):
        for x in range(left[y], right[y]):
            canvas[y][x] = value


def cut(canvas, cover, below, dy=0):
    """The canvas (a sprite canvas dy lines below the craft's) without the pixels hidden by cover."""
    out = [list(r) for r in canvas]
    parity = (sprite_y(below) - 50) & 1
    for y in range(SPRH):
        row = cover[(y + parity + dy) >> 1]
        for x in range(SPRW):
            if row[x]:
                out[y][x] = 0
    return out


def sprite_canvas(yaw, tilt, below=BELOW, cover=None):
    """SPRH rows of SPRW values 0 (transparent) .. 3. With cover (see render_world) the pixels
    that something nearer hides are 0: canvas row y is on bitmap row r0 + ((y + parity) >> 1),
    parity = (sprite_y(below) - 50) & 1."""
    cols = matrix(yaw, tilt)
    pts = [(x, y + CVY) for x, y in canvas_points(cols, below)]
    assert all(0 <= x <= SPRW and 0 <= y <= SPRH for x, y in pts), (yaw, tilt, below, pts)
    light = [R.dot3(cols[j], R.LIGHT) for j in range(3)]
    canvas = [[0] * SPRW for _ in range(SPRH)]
    for ids, normal, fixed in FACES:
        (ax, ay), (bx, by), (cx, cy) = p = [pts[i] for i in ids]
        if (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) > 0:
            _triangle(canvas, p, fixed or pattern_class(R.dot3(normal, light)))
    return cut(canvas, cover, below) if cover is not None else canvas


def sprite_bytes(canvas):
    """256 bytes as in the VIC bank: top left, top right, bottom left, bottom right."""
    data = [0] * 256
    for y, row in enumerate(canvas):
        for x, v in enumerate(row):
            data[(y // 21) * 128 + (x // 12) * 64 + (y % 21) * 3 + (x % 12) // 4] |= v << (6 - 2 * (x % 4))
    return bytes(data)


# hardware sprite position of canvas pixel (0, 0): x = 24 + 2 * bitmap pixel, y = 50 + line
SPRITE_X = 24 + 2 * (L.CX - SPRW // 2)


def sprite_y(below=BELOW):
    return 50 + 2 * L.CY + centre_line(below) - CVY


def screen_image(img, screen, yaw, tilt, below=BELOW, plume=None, cover=None, pool=None, paint=None):
    """VIC colour of every pixel of the 320 x 200 screen: bitmap with the sprites over it."""
    land = L.colour_image(img, screen)
    out = [[land[y // 2][x // 2] for x in range(320)] for y in range(200)]
    if paint:                                   # the panel: the sprites are in front of it
        paint(out)
    if pool is not None:                        # the multiplexer (lander_mux): every sprite by its hardware number
        import lander_mux as MX
        import lander_shots as SS
        canvas_c = sprite_canvas(yaw, tilt, below, cover)
        sprites = []
        for e, hw in MX.schedule(MX.craft_entries(sprite_y(below)) + pool)[2]:
            if e.hw is None:
                rows, colours = MX.shape(e.ptr), {1: SPRITE_COLOURS[1], 2: e.col, 3: SPRITE_COLOURS[3]}
                if e.ptr - SS.SHOT_PTR in shot_cover:
                    rows = SS.cut_shape(rows, shot_cover[e.ptr - SS.SHOT_PTR])
            else:                               # the craft (blocks 16 .. 19) or the exhaust (20 .. 23): a quarter of its canvas
                canvas, colours = (canvas_c, SPRITE_COLOURS) if e.ptr < 20 else (plume[0], plume[2])
                k = e.ptr & 3
                r0, c0 = 21 * (k >> 1), 12 * (k & 1)
                rows = [row[c0:c0 + 12] for row in canvas[r0:r0 + 21]]
            sprites.append((hw, e.x, e.y, rows, colours))
        MX.paint(out, sprites)
        return out
    if plume:                                   # (canvas, line of its top, colours): behind the craft
        canvas, top, colours = plume
        for y, row in enumerate(canvas):
            for x, v in enumerate(row):
                if v:
                    sx, sy = SPRITE_X - 24 + 2 * x, top - 50 + y
                    out[sy][sx] = out[sy][sx + 1] = colours[v]
    for y, row in enumerate(sprite_canvas(yaw, tilt, below, cover)):
        for x, v in enumerate(row):
            if v:
                sx, sy = SPRITE_X - 24 + 2 * x, sprite_y(below) - 50 + y
                out[sy][sx] = out[sy][sx + 1] = SPRITE_COLOURS[v]
    return out
