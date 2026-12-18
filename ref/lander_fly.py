"""Reference for flying the craft (stage 3): thrust, gravity, drag, the ground,
landing on the pad and crashing. lander.asm with FLY=1 (fly.asm) must match it bit
for bit.

The joystick turns and tilts the craft, and the tilt pushes it sideways: a leaning
craft flies where it leans, with no button. Fire is the engine for going up. On the
ground nothing moves sideways until fire lifts the craft. Fire burns fuel; with an
empty tank the engine is dead (no thrust at all). The hover engine (fire) burns
FUEL_BURN a frame, a sideways push (stick held) SIDE_BURN. Both throw out
particles (lander_plume.py). Standing on the pad refuels. A
landing scores points, once per flight, when the craft went up high enough. Units:
    x, z     camera position, tiles in 8.16 (the 8.8 part is camx / camz)
    vx, vz   tiles / 65536 per frame
    alt      height of the craft's centre above the sea, world units in 8.8
    vy       world units / 256 per frame, up is positive
The camera follows the craft, but never goes below CAMFLOOR; nearer the ground the
craft moves down on the screen instead.
"""
import lander as L
import lander_objects as OB
import lander_plume as PL
import lander_shots as SS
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
FUEL_MAX, FUEL_BURN, REFUEL = 16384, 4, 128    # burn and refuel per frame; the tank shows fuel >> 8 pixels
SIDE_BURN = 2                   # while the stick pushes the craft sideways
EMIT_HOVER, EMIT_SIDE, HOVER_VY = 2, 1, 4       # particles a frame; their downward speed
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
            "yaw": 0, "tilt": 0, "mode": LANDED, "timer": 0, "fuel": FUEL_MAX, "score": 0, "armed": 0,
            "plume": PL.EMPTY, "rng": PL.SEED, "blink": 0, "shots": SS.EMPTY, "cool": 0}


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
    emit = vyb = exv = 0                        # exhaust: particles, their speed down and sideways
    if s["fuel"] > 0:                           # an empty tank: no thrust at all
        burn = 0
        if fire or s["mode"] == FLYING:         # standing on the ground, tilting does not slide
            s["vx"] += (-x1 * THRUST_SIDE) >> 6
            s["vz"] += (-z1 * THRUST_SIDE) >> 6
            exv = x1 >> 4                       # the exhaust goes the other way than the push
            vyb = (-z1) >> 5                    # forward: towards the camera, which is down the screen
            if joy & 15:
                burn, emit = SIDE_BURN, EMIT_SIDE
        if fire:
            s["vy"] += THRUST_UP
            burn += FUEL_BURN
            emit, vyb = EMIT_HOVER, vyb + HOVER_VY
        s["fuel"] = max(0, s["fuel"] - burn)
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
    return emit, vyb, exv


def ground_height(s):
    return SH.ground(cam_x(s), cam_z(s), 0, SH.SHIPZ)


def craft_tile(s):
    """Map column and row of the tile under the craft."""
    tx = (cam_x(s) >> 8) * L.T + ((cam_x(s) & 255) * L.T >> 8)
    tz = (cam_z(s) >> 8) * L.T + ((cam_z(s) & 255) * L.T >> 8) + SHIPREL
    return (tx // L.T) & L.MASK, (tz // L.T) & L.MASK


def craft_cell(s):
    """Map column and row of the tile under the craft and the position in it (0..T-1)."""
    wx = (cam_x(s) >> 8) * L.T + ((cam_x(s) & 255) * L.T >> 8)
    wz = (cam_z(s) >> 8) * L.T + ((cam_z(s) & 255) * L.T >> 8) + SHIPREL
    return (wx // L.T) & L.MASK, (wz // L.T) & L.MASK, wx % L.T, wz % L.T


def floor_height(s):
    """Ground under the craft, plus the object it is over (flying into one is a crash)."""
    h = ground_height(s)
    if OB.ENABLED:
        h += OB.height_at(*craft_cell(s))
    return h


def over_pad(s):
    tx, tz = craft_tile(s)
    return L.TMAP[tz][tx] >> 4 == L.PAD


EXTRA_FLOOR = None             # a program's own solid things: s -> a floor in units over the craft, or None


def _contact(s):
    floor = (floor_height(s) + GEAR) * 256
    if EXTRA_FLOOR and s["mode"] != CRASHED:
        extra = EXTRA_FLOOR(s)
        if extra:
            floor = extra * 256
    if s["mode"] == CRASHED:
        s["alt"] = max(s["alt"], floor)             # (a craft that crashed in the air stays there)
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
    s["blink"] = (s["blink"] + 1) & 255
    exhaust, fresh = (0, 0, 0), False
    if s["mode"] == CRASHED:
        s["timer"] -= 1
        if s["timer"] == 0:
            s = dict(fly_start(), score=s["score"])     # try again from the pad, with a full tank
            fresh = True
        else:
            s["yaw"] = (s["yaw"] + 16) & 255    # tumble
    else:
        _steer(s, joy)
        exhaust = _engine(s, joy)
    if not fresh:
        s["plume"], s["rng"] = PL.step(s["plume"], s["rng"], *exhaust)
        SS.step(s, joy)
    _contact(s)
    return s


def fly_ticks(state, joy, n):
    """The physics runs once per video frame; a picture that stays for n video frames (2 at 25 or
    30 pictures a second) gets n ticks, with the joystick read once. wait_flip counts n; it is 0
    when the picture is ready before the next video frame (no sync), then nothing moves."""
    for _ in range(n):
        state = fly_step(state, joy)
    return state


def view(s):
    """(camera height, how far the craft is below the camera)."""
    alt = s["alt"] >> 8
    camh = max(CAMFLOOR, alt + SH.BELOW)
    return camh, camh - alt


def render(s):
    """Logical image, class of every pixel, camera height, below: landscape and shadow."""
    camh, below = view(s)
    img, cls = SH.render_world(cam_x(s), cam_z(s), camh, s["yaw"], s["tilt"], below=below,
                               shots=SS.views(s, camh))
    return img, cls, camh, below
