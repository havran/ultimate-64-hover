"""The game's sound on the SID. Spec for mega/sound.asm and mega/sound_hud.asm.

It is worked out once a picture (25 a second), from the state after the picture's ticks and from
what the last picture left (mode, pads visited).

voice 1   the engine: noise while the plume is fed, lower for the lift than for the sideways jets
voice 2   warnings: fast high beeps low over the ground at a speed the craft would break at, else
          short low beeps while the tank is under a quarter
voice 3   the tunes: a touch down, a new pad, all nine, a crash, the last crash
"""
import lander_fly as F

NONE = 255
# registers, from $d400
V1FH, V1CTRL, V2FH, V2CTRL, V3FH, V3CTRL = 1, 4, 8, 11, 15, 18
INIT = [0] * 25
INIT[5], INIT[6] = 0x00, 0xA6                   # voice 1: at once, a soft tail
INIT[9], INIT[12], INIT[13] = 0x08, 0x00, 0xF0  # voice 2: a square wave, no tail
INIT[19], INIT[20] = 0x00, 0xF8                 # voice 3: full while the gate is on, 0.3 s out
INIT[24] = 0x0F                                 # full volume

TRI, SAW, NOISE, PULSE, GATE = 0x10, 0x20, 0x80, 0x40, 1
ENGINE_HOVER, ENGINE_SIDE = 5, 11               # the noise's frequency, high byte
WARN_HEIGHT, WARN_FH = 48, 60                   # pixels over the floor; the beep's frequency
FUEL_LOW_HI, FUEL_FH = F.FUEL_MAX >> 10, 14     # fuel >> 8 under this: a quarter tank

# note frequencies (high bytes, PAL)
C4, E4, G4, C5, E5, G5, C6 = 17, 22, 26, 35, 44, 52, 70
_boom = [(NOISE, 24, 3), (NOISE, 16, 4), (NOISE, 10, 5), (NOISE, 6, 8)]
TUNES = {                                       # (waveform, frequency, pictures)
    "thud": [(NOISE, 3, 2)],
    "pad": [(TRI, C5, 3), (TRI, E5, 3), (TRI, G5, 3), (TRI, C6, 7)],
    "win": [(TRI, C5, 4), (TRI, E5, 4), (TRI, G5, 4), (TRI, C6, 8), (TRI, G5, 4), (TRI, C6, 18)],
    "crash": _boom,
    "over": _boom + [(SAW, G4, 9), (SAW, E4, 9), (SAW, C4, 22)],
}


def table():
    """(the tunes' bytes, {name: offset}): three bytes a note, a 0 ends a tune."""
    data, at = [], {}
    for name, notes in TUNES.items():
        at[name] = len(data)
        for wave, freq, ticks in notes:
            data += [wave | GATE, freq, ticks]
        data.append(0)
    return data, at


DATA, START = table()


def start():
    """What the sound keeps between pictures, and the SID's registers."""
    return {"mode": F.LANDED, "visited": 1, "at": NONE, "left": 0, "ctrl": 0, "beep": 0, "sid": tuple(INIT)}


def sound(snd, state, height):
    """The next picture's sound. height: of the craft over its floor (only used while flying)."""
    snd, sid = dict(snd), list(snd["sid"])
    mode, visited = state["mode"], state["visited"]

    tune = None
    if mode == F.CRASHED and snd["mode"] != F.CRASHED:
        tune = "over" if state["lives"] == 0 else "crash"
    elif mode == F.LANDED and snd["mode"] == F.FLYING:
        if visited == snd["visited"]:
            tune = "thud"
        else:
            tune = "win" if state["target"] == NONE else "pad"
    snd["mode"], snd["visited"] = mode, visited

    if tune:
        snd["at"], snd["left"] = START[tune], 0
    if snd["at"] != NONE:
        at = snd["at"]
        if snd["left"] == 0 and DATA[at] == 0:          # the tune's end: let the last note ring out
            sid[V3CTRL] = snd["ctrl"] & ~GATE
            snd["at"] = NONE
        else:
            if snd["left"] == 0:
                sid[V3FH], sid[V3CTRL], snd["ctrl"] = DATA[at + 1], DATA[at], DATA[at]
                snd["left"], snd["at"] = DATA[at + 2], at + 3
            snd["left"] -= 1

    if state["emit"]:
        sid[V1FH] = ENGINE_HOVER if state["emit"] == F.EMIT_HOVER else ENGINE_SIDE
        sid[V1CTRL] = NOISE | GATE
    else:
        sid[V1CTRL] = NOISE

    snd["beep"] = (snd["beep"] + 1) & 255
    on = False
    if mode == F.FLYING:
        unsafe = -state["vy"] > F.LAND_VY or abs(state["vx"]) > F.LAND_VH or abs(state["vz"]) > F.LAND_VH
        if height < WARN_HEIGHT and unsafe:
            sid[V2FH], on = WARN_FH, bool(snd["beep"] & 2)
        elif state["fuel"] >> 8 < FUEL_LOW_HI:
            sid[V2FH], on = FUEL_FH, snd["beep"] & 15 < 3
    sid[V2CTRL] = PULSE | (GATE if on else 0)

    snd["sid"] = tuple(sid)
    return snd
