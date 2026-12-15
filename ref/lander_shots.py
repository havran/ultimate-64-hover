"""Shots (stage 6): the craft fires along its nose; lander.asm with FLY=1 (shots.asm) must match
this bit for bit.

The button is RETURN or the fire button of a joystick in port 1 (the fire button of port 2 is the
hover engine); the injected bit is JOY_SHOT. A shot is a world point: x, z in tiles in 8.8 (as the
camera), alt in world units in 8.8, v in tiles / 256 per tick; `life` ticks are left, 0 = free.
It flies on a straight line along the craft's nose (x and z of the rotation's third column, halved)
at the height of the craft minus SHOT_DROP and dies when its time is up or the ground is as high as it.

The picture of a shot is a sprite from the multiplexer's pool (lander_mux): the point is projected
as the craft is (camera position, camera height, 1/z), and the shape is put on it. A shot is not
hidden by hills or objects nearer than it, and objects do not stop it (yet).
"""
import lander as L
import lander_mux as MX
import lander_ship as SH

R = L.R

NSHOT = 4
SHOT_LIFE = 36                  # ticks (0.7 s at 50 a second)
SHOT_COOL = 8                   # ticks between two shots
SHOT_DROP = 8                   # world units below the craft's centre: not in the gap behind its sprites
JOY_SHOT = 32
SHOT_PTR = MX.PTR0 + 5          # block of the shape
SHOT_COL = 7                    # yellow, the shape's own colour
CELLX, CELLY = 6, 3             # the cell of the shape that sits on the projected point (cell column, line)
SHIPREL = SH.SHIPZ - L.ZNEAR    # the craft is this far beyond the camera's nearest corner row (world units)
RELZ_MAX = 640                  # depth beyond which the 1/z table ends
CRASHED = 2

DEAD = (0, 0, 0, 0, 0, 0)       # x, z, alt, vx, vz, life
EMPTY = (DEAD,) * NSHOT


def _signed(v):
    v &= 0xFFFF
    return v - 65536 if v >= 32768 else v


def ground_at(x, z):
    """Height of the ground at the world point (x, z), tiles in 8.8 (bilinear, 32 steps a tile)."""
    ix, iz, fx, fz = x >> 8, z >> 8, (x & 255) >> 3, (z & 255) >> 3
    h = lambda a, b: L.HMAP[b & L.MASK][a & L.MASK]
    front = SH._lerp(h(ix, iz), h(ix + 1, iz), fx)
    back = SH._lerp(h(ix, iz + 1), h(ix + 1, iz + 1), fx)
    return SH._lerp(front, back, fz)


def step(s, joy):
    """Move the shots, count down the pause, fire (s: the state after the engine moved the craft)."""
    shots = []
    for x, z, alt, vx, vz, life in s["shots"]:
        if life:
            life -= 1
            if life:
                x, z = (x + vx) & 0xFFFF, (z + vz) & 0xFFFF
                if ground_at(x, z) >= alt >> 8:
                    life = 0
        shots.append((x, z, alt, vx, vz, life) if life else DEAD)
    cool = max(0, s["cool"] - 1)
    if joy & JOY_SHOT and cool == 0 and s["mode"] != CRASHED:
        for i, shot in enumerate(shots):
            if not shot[5]:
                nx, _, nz = SH.matrix(s["yaw"], s["tilt"])[2]
                shots[i] = ((s["x"] >> 8) & 0xFFFF, ((s["z"] >> 8) + SHIPREL * 8) & 0xFFFF,
                            s["alt"] - SHOT_DROP * 256, (nx >> 1) & 0xFFFF, (nz >> 1) & 0xFFFF, SHOT_LIFE)
                cool = SHOT_COOL
                break
    s["shots"], s["cool"] = tuple(shots), cool


def entry(shot, camx, camz, camh):
    """The multiplexer entry of a shot as seen from the camera (camx, camz in tiles 8.8), or None."""
    x, z, alt, _, _, life = shot
    if not life:
        return None
    relx = _signed(x - camx) >> 3                       # world units
    relz = _signed(z - camz) >> 3
    if not 0 <= relz < RELZ_MAX:
        return None
    r = L.RECIPZ[L.ZNEAR + relz]
    sx = L.CX + R.project(relx, r)
    dh = camh - (alt >> 8)
    if dh <= 0:
        return None
    sy = L.CY + ((dh * r) >> 8)
    if not (0 <= sx < 160 and 0 <= sy < 80):
        return None
    return MX.Entry(24 + 2 * (sx - CELLX), 50 + 2 * sy - CELLY, SHOT_PTR, SHOT_COL)


def entries(s, camh):
    """The entries of the picture of state s, in the order of the shots."""
    return [e for e in (entry(sh, s["x"] >> 8, s["z"] >> 8, camh) for sh in s["shots"]) if e]
