"""Reference for flying the craft (stage 3): thrust, gravity, drag, the ground,
landing on the pad and crashing. lander.asm with FLY=1 (fly.asm) must match it bit
for bit.

The joystick turns and tilts the craft, and the tilt pushes it sideways: a leaning
craft flies where it leans, with no button. Fire is the engine for going up. On the
ground nothing moves sideways until fire lifts the craft. Fire burns fuel; with an
empty tank the engine is dead (no thrust at all). Standing on the pad refuels. A
landing scores points, once per flight, when the craft went up high enough. Units:
    x, z     camera position, tiles in 8.16 (the 8.8 part is camx / camz)
    vx, vz   tiles / 65536 per frame
    alt      height of the craft's centre above the sea, world units in 8.8
    vy       world units / 256 per frame, up is positive
The camera follows the craft, but never goes below CAMFLOOR; nearer the ground the
craft moves down on the screen instead.
"""
import lander as L
import lander_ship as SH

R = L.R

GRAVITY = 5                     # vy per frame
THRUST_UP = 13                  # vy per frame while fire is pressed
THRUST_SIDE = 160               # vx, vz per frame = (matrix element * THRUST_SIDE) >> 6
DRAGSH = 6                      # every velocity loses 1/64 of itself per frame
GEAR = 10                       # the craft's centre stands this high over the ground
ALT_MAX = 175                   # ceiling
CAMFLOOR = 140                  # lowest camera height
LAND_VY, LAND_VH, LAND_TILT = 200, 600, 6       # soft enough to land
CRASH_FRAMES = 75
FUEL_MAX, FUEL_BURN, REFUEL = 2560, 5, 16       # per frame; the tank shows fuel >> 5 pixels
ARM_HEIGHT = 30                 # a landing counts after being this high above the ground
LAND_SCORE = 100
FLYING, LANDED, CRASHED = 0, 1, 2
SHIPREL = SH.SHIPZ - L.ZNEAR    # the craft is this far beyond the nearest corner row

# start: standing on the middle of the pad (tile units in 8.8, 8 units per world unit)
STARTX = (L.PADX * 256 + L.PADN * 128) & 0xFFFF
STARTZ = (L.PADZ * 256 + L.PADN * 128 - SHIPREL * 8) & 0xFFFF
STARTALT = (L.PADH + GEAR) * 256


def fly_start():
    return {"x": STARTX << 8, "z": STARTZ << 8, "alt": STARTALT, "vx": 0, "vz": 0, "vy": 0,
            "yaw": 0, "tilt": 0, "mode": LANDED, "timer": 0, "fuel": FUEL_MAX, "score": 0, "armed": 0}


def cam_x(s):
    return s["x"] >> 8


def cam_z(s):
    return s["z"] >> 8


def _steer(s, joy):
    want = SH.DIRECTIONS[joy & 15]              # fire does not mask a direction here
    if want is not None:
        diff = (want - s["yaw"]) & 255
        if diff:
            step = min(SH.YSTEP, diff) if diff <= 128 else -min(SH.YSTEP, 256 - diff)
            s["yaw"] = (s["yaw"] + step) & 255
    goal = SH.TILTMAX if want is not None else 0
    s["tilt"] += max(-SH.TSTEP, min(SH.TSTEP, goal - s["tilt"]))


def _engine(s, joy):
    """One frame of the velocities and the position."""
    x1, _, z1 = SH.matrix(s["yaw"], s["tilt"])[1]       # the craft's "down"
    fire = joy & L.JOY_FIRE
    if s["fuel"] > 0:                           # an empty tank: no thrust at all
        if fire or s["mode"] == FLYING:         # standing on the ground, tilting does not slide
            s["vx"] += (-x1 * THRUST_SIDE) >> 6
            s["vz"] += (-z1 * THRUST_SIDE) >> 6
        if fire:
            s["vy"] += THRUST_UP
            s["fuel"] = max(0, s["fuel"] - FUEL_BURN)
    s["vy"] -= GRAVITY
    for k in ("vx", "vz", "vy"):
        assert -8192 <= s[k] < 8192             # the 6502 takes v >> 6 from one byte
        s[k] -= s[k] >> DRAGSH
    s["x"] = (s["x"] + s["vx"]) & 0xFFFFFF
    s["z"] = (s["z"] + s["vz"]) & 0xFFFFFF
    s["alt"] += s["vy"]
    if s["alt"] >= ALT_MAX * 256:
        s["alt"], s["vy"] = ALT_MAX * 256, 0
    assert s["alt"] >= 0


def ground_height(s):
    return SH.ground(cam_x(s), cam_z(s), 0, SH.SHIPZ)


def over_pad(s):
    tx = (cam_x(s) >> 8) * L.T + ((cam_x(s) & 255) * L.T >> 8)
    tz = (cam_z(s) >> 8) * L.T + ((cam_z(s) & 255) * L.T >> 8) + SHIPREL
    return L.TMAP[(tz // L.T) & L.MASK][(tx // L.T) & L.MASK] >> 4 == L.PAD


def _contact(s):
    floor = (ground_height(s) + GEAR) * 256
    if s["mode"] == CRASHED:
        s["alt"] = floor
    elif s["alt"] <= floor:
        if s["mode"] == FLYING:
            soft = (-s["vy"] <= LAND_VY and abs(s["vx"]) <= LAND_VH and abs(s["vz"]) <= LAND_VH
                    and s["tilt"] <= LAND_TILT)
            if soft and over_pad(s):
                s["mode"] = LANDED
                if s["armed"]:
                    s["score"] = (s["score"] + LAND_SCORE) % 100000
                    s["armed"] = 0
            else:
                s["mode"], s["timer"] = CRASHED, CRASH_FRAMES
        s["alt"] = floor
        s["vx"] = s["vz"] = s["vy"] = 0
    else:
        s["mode"] = FLYING
        if (s["alt"] >> 8) - (floor >> 8) >= ARM_HEIGHT:
            s["armed"] = 1
    if s["mode"] == LANDED:
        s["fuel"] = min(FUEL_MAX, s["fuel"] + REFUEL)


def fly_step(state, joy):
    """State after one frame with the joystick bits joy."""
    s = dict(state)
    if s["mode"] == CRASHED:
        s["timer"] -= 1
        if s["timer"] == 0:
            s = dict(fly_start(), score=s["score"])     # try again from the pad, with a full tank
        else:
            s["yaw"] = (s["yaw"] + 16) & 255    # tumble
    else:
        _steer(s, joy)
        _engine(s, joy)
    _contact(s)
    return s


def view(s):
    """(camera height, how far the craft is below the camera)."""
    alt = s["alt"] >> 8
    camh = max(CAMFLOOR, alt + SH.BELOW)
    return camh, camh - alt


def render(s):
    """Logical image, class of every pixel, camera height, below: landscape and shadow."""
    camh, below = view(s)
    img, cls = SH.render_world(cam_x(s), cam_z(s), camh, s["yaw"], s["tilt"])
    return img, cls, camh, below
