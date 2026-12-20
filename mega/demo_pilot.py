"""The demo's autopilot: flies the game on the reference (ref_land.tick), shoots as many saucers as it
can on the way, lands on PADS pads, and writes the sticks as mega/demo.tape.

    python mega/demo_pilot.py            plan and write mega/demo.tape (a few minutes)
    python mega/demo_pilot.py --nohunt   only the pads
    python mega/demo_pilot.py --cut      shorten the mega/demo.tape there is to PADS pads (seconds)

The pilot is a short look-ahead (model predictive control): at every third tick it tries each stick
position, with and without the engine, runs the reference a few ticks forward and keeps the one that
ends best. An attack on a saucer is tried in the reference too (direction, side, height, where the
run starts) and only one that brings it down without a crash is used. The tape is therefore exactly
what the reference does: the 6502 matches the reference tick for tick (mega/test_land.py).

Tape: pairs (stick bits of a tick, number of ticks), as the 6502's demo_in (mega/lowcode.asm) reads
them from the REU; the ticks end REST ticks after the last pad, and the program goes back to its start screen.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.dirname(HERE))
import ref_land as G  # noqa: E402

F, L, SH = G.F, G.L, G.SH
UP, DOWN, LEFT, RIGHT, FIRE, SHOT = L.JOY_UP, L.JOY_DOWN, L.JOY_LEFT, L.JOY_RIGHT, L.JOY_FIRE, G.JOY_SHOT
T = L.T
SHIPREL_T = F.SHIPREL / T               # the craft is this many tiles beyond the camera's row
V = G.SIDE_STEP / 65536.0               # tiles a tick for one unit of velocity
DIRS8 = [(RIGHT, (1, 0)), (UP | RIGHT, (1, 1)), (UP, (0, 1)), (UP | LEFT, (-1, 1)),
         (LEFT, (-1, 0)), (DOWN | LEFT, (-1, -1)), (DOWN, (0, -1)), (DOWN | RIGHT, (1, -1))]
CANDS = [0] + [bits for bits, _ in DIRS8]
PADS = 2                                # the demo lands on so many pads ...
REST = 100                              # ... and stands on the last one for two seconds
CLEAR = 38                              # units over the highest thing ahead


def unit(v):
    n = math.hypot(*v)
    return (v[0] / n, v[1] / n) if n else (0.0, 0.0)


# ------------------------------------------------------------------ the world
def tile_top(gx, gz):
    gx, gz = gx & 511, gz & 511
    h = L.HMAP[gz][gx]
    kind = G.OBJ.at(gx, gz, h)
    if kind:
        spec = G.OBJ.SPEC[kind]
        h += spec["wall"] + spec["roof"]
    return h


SAUCERS = []
for _bx in range(64):
    for _bz in range(64):
        _h = G.WD.NOISE[(G.WD.NOISE[_bx ^ G.SAUCER_XOR] + _bz) & 255]
        if not _h & 0x80:
            continue
        _tx, _tz = _bx << 3 | _h & 7, _bz << 3 | _h >> 3 & 7
        if L.HMAP[_tz][_tx]:
            SAUCERS.append({"tx": _tx, "tz": _tz, "m": G.saucer_size(_h), "bx": _bx, "bz": _bz,
                            "ground": L.HMAP[_tz][_tx], "h": _h,
                            "x": _tx + 0.5, "z": _tz + 0.5})


def height_of(sc, s, ahead=0):
    """A saucer's height so many ticks from now."""
    return sc["ground"] + G.saucer_hover(sc["h"], s["spin"] + ahead)


def alive(s, sc):
    return not G.saucer_dead(s["sd"], sc["bx"], sc["bz"])


def pos(s):
    return s["x"] / 65536.0, s["z"] / 65536.0 + SHIPREL_T


def vel(s):
    return s["vx"] * V, s["vz"] * V


def wrap(v):
    return (v + 256.0) % 512.0 - 256.0


def rel(a, b):
    """The way from a to b over the world's edge (it wraps at 512 tiles)."""
    return wrap(b[0] - a[0]), wrap(b[1] - a[1])


def dist(a, b):
    return math.hypot(*rel(a, b))


def near(p, a):
    """The point p as the copy of it that is closest to a."""
    d = rel(a, p)
    return a[0] + d[0], a[1] + d[1]


def ceiling(s, a, b, ignore=None, ahead=16.0):
    """The highest thing (ground, object, a saucer's top) within a tile and a half of the line from a
    towards b, up to `ahead` tiles on."""
    n = max(1, int(min(ahead, dist(a, b))))
    u = unit(rel(a, b))
    top = 0
    close = [sc for sc in SAUCERS if alive(s, sc) and sc is not ignore and abs(wrap(sc["x"] - a[0])) < ahead + 4
             and abs(wrap(sc["z"] - a[1])) < ahead + 4]
    tops = [(sc, max(height_of(sc, s, t) for t in range(0, 101, 20)) + G.SAUCER_REACH * sc["m"]) for sc in close]
    for i in range(n + 1):
        px, pz = a[0] + u[0] * i, a[1] + u[1] * i
        for dx in (-1, 0, 1):
            for dz in (-1, 0, 1):
                top = max(top, tile_top(int(px) + dx, int(pz) + dz))
        for sc, high in tops:
            if abs(wrap(sc["x"] - px)) < sc["m"] + 1.6 and abs(wrap(sc["z"] - pz)) < sc["m"] + 1.6:
                top = max(top, high)
    return top


# ------------------------------------------------------------------ the tape
class Flight:
    def __init__(self):
        self.s = G.start()
        self.sticks = []

    def tick(self, joy):
        self.s = G.tick(self.s, joy)
        self.sticks.append(joy)
        return self.s

    def mark(self):
        return self.s, len(self.sticks)

    def back(self, mark):
        self.s, n = mark
        del self.sticks[n:]


def rollout(s, joy, k):
    for _ in range(k):
        s = G.tick(s, joy)
        if s["mode"] == F.CRASHED:
            return None
    return s


def choose(s, cost, k=12, sticks=CANDS, extra=0, fires=(0, FIRE)):
    best = None
    for st in sticks:
        for fr in fires:
            joy = st | fr | extra
            e = rollout(s, joy, k)
            if e is None:
                continue
            c = cost(e)
            if best is None or c < best[0]:
                best = (c, joy)
    return best[1] if best else FIRE | extra


def alt_stop(e):
    """Where the height ends up if the vertical speed is braked as hard as it can."""
    vy = e["vy"] / 256.0
    decel = 5 / 256.0 if vy > 0 else 8 / 256.0
    return e["alt"] / 256.0 + math.copysign(vy * vy / (2 * decel), vy)


def transit_cost(P, alt_goal, tol=0.0, valt=0.1):
    def cost(e):
        x, z = pos(e)
        vx, vz = vel(e)
        d = max(0.0, math.hypot(*rel((x + 16 * vx, z + 16 * vz), P)) - tol)
        c = d + valt * abs(alt_stop(e) - alt_goal)
        if e["alt"] / 256.0 < F.floor_height(e) + F.GEAR + 8:
            c += 40
        return c
    return cost


def goto(f, P, alt_fn, tol=0.35, vmax=0.02, limit=900, ignore=None, hold=6):
    """Fly to P and stop there (coast to a halt). alt_fn(state) -> the height wanted."""
    n = 0
    while n < limit:
        s = f.s
        x, z = pos(s)
        vx, vz = vel(s)
        if dist((x, z), P) < tol and math.hypot(vx, vz) < vmax and s["mode"] == F.FLYING:
            return True
        if s["mode"] == F.CRASHED:
            return False
        goal = alt_fn(s)
        joy = choose(s, transit_cost(P, goal, tol=0.1))
        for _ in range(hold):
            f.tick(joy)
            n += 1
            if f.s["mode"] == F.CRASHED:
                return False
    return False


def cruise_alt(P, ignore=None):
    def alt_fn(s):
        a = pos(s)
        top = ceiling(s, a, P, ignore=ignore)
        return min(F.ALT_MAX - 5, top + CLEAR)
    return alt_fn


# ------------------------------------------------------------------ pads
def pad_centre(i):
    px, pz, ph = G.PADS[i]
    return (px + 1.5, pz + 1.5), ph


def land(f, pad):
    """Over the pad's middle at a safe height, then down gently. True if it stands on the pad."""
    P, ph = pad_centre(pad)
    s0 = f.s
    top = max(tile_top(int(P[0]) + dx, int(P[1]) + dz) for dx in (-2, -1, 0, 1, 2) for dz in (-2, -1, 0, 1, 2))
    hover = ph + F.GEAR + 30
    if not goto(f, P, lambda s: max(hover, min(F.ALT_MAX - 5, ceiling(s, pos(s), P) + CLEAR)) if dist(pos(s), P) > 4 else hover,
                tol=1.0, vmax=0.01, limit=3000):
        return False
    for _ in range(400):
        s = f.s
        if s["mode"] == F.LANDED:
            return True
        if s["mode"] == F.CRASHED:
            return False
        x, z = pos(s)
        vx, vz = vel(s)
        e = rel((x, z), P)
        height = s["alt"] / 256.0 - (ph + F.GEAR)
        want = -110 if height > 8 else -60
        joy = FIRE if s["vy"] < want else 0
        if math.hypot(*e) > 0.45 or math.hypot(vx, vz) > 0.03:        # drifted: a push (only while high)
            if height > 14:
                joy = choose(s, transit_cost(P, hover - 20, tol=0.2), k=3)
        for _ in range(2):
            f.tick(joy)
    return f.s["mode"] == F.LANDED


def takeoff_and_land(f, pad, hunt=None):
    """From the pad the craft stands on to the next one."""
    P, ph = pad_centre(pad)
    # straight up first: clear of the pad and of anything in the way
    for _ in range(3 * 12):
        f.tick(FIRE)
    if hunt:
        hunt(f, P)
    return land(f, pad)


# ------------------------------------------------------------------ saucers
def attack(f, sc, d, lat, dalt, dacc, nacc, fire_ticks=70):
    """Try one attack run from the current state; True if the saucer is down and the craft is fine
    (the flight f is left where it ended), else False (the caller goes back)."""
    bits, dv = DIRS8[d]
    dv = unit(dv)
    perp = (-dv[1], dv[0])
    S = (sc["x"], sc["z"])
    W = (S[0] - dv[0] * dacc + perp[0] * lat, S[1] - dv[1] * dacc + perp[1] * lat)
    def level(s, ahead=12):
        return height_of(sc, s, ahead) + dalt

    # A: to the start of the run, at the saucer's height, then the nose along the run
    def alt_fn(s):
        floor_ahead = ceiling(s, pos(s), W, ignore=sc) + CLEAR // 2
        return max(level(s), min(F.ALT_MAX - 5, floor_ahead)) if dist(pos(s), W) > 3 else level(s)
    if not goto(f, W, alt_fn, tol=0.45, vmax=0.015, limit=600, ignore=sc):
        return False
    # B: the nose round (the stick pushes on at the same time), and speed up
    want_yaw = SH.DIRECTIONS[bits]
    n = 0
    while n < 40 and (n < nacc or f.s["yaw"] != want_yaw):
        s = f.s
        alt_goal = level(s)
        joy = choose(s, lambda e: abs(e["alt"] / 256.0 - alt_goal) + 3 * abs(e["vy"]) / 256.0, k=3, sticks=[bits])
        f.tick(joy)
        n += 1
        if f.s["mode"] == F.CRASHED:
            return False
    # C: coast and fire
    for t in range(fire_ticks):
        s = f.s
        if not alive(s, sc):
            break
        x, z = pos(s)
        r = rel((x, z), S)
        ahead = r[0] * dv[0] + r[1] * dv[1]
        if ahead < 0.6 * sc["m"] + 0.4:
            return False                                    # too close: it would be a crash
        alt_goal = level(s)
        extra = SHOT if abs(s["tilt"]) <= 4 and s["mode"] == F.FLYING and in_sight(s, sc) else 0
        joy = choose(s, lambda e: abs(alt_stop(e) - alt_goal), k=3, sticks=[0], extra=extra)
        f.tick(joy)
        if f.s["mode"] == F.CRASHED:
            return False
    return not alive(f.s, sc) and f.s["mode"] == F.FLYING


FIRE_RANGE = 6.0                        # tiles: farther away a saucer is small and hard to see


def in_sight(s, sc):
    """The saucer is near enough, in the part of the view that is not fogged or at its edge."""
    cam = (s["x"] / 65536.0, s["z"] / 65536.0)
    r = rel(cam, (sc["x"], sc["z"]))
    return 1.0 <= r[1] <= 8.0 and abs(r[0]) <= 4.5 and dist(pos(s), (sc["x"], sc["z"])) <= FIRE_RANGE


def try_hunt(f, sc, toward):
    """Search an attack that works; leave f after it. True when it brought the saucer down."""
    base = f.mark()
    a = pos(f.s)
    order = sorted(range(8), key=lambda i: -(unit(DIRS8[i][1])[0] * toward[0] + unit(DIRS8[i][1])[1] * toward[1]))
    for d in order[:4]:
        for dalt in (0, -4, 4, -8):
            for lat in (0.6, -0.6, 0.0, 1.2, -1.2, 0.3, -0.3):
                for dacc in (4.5, 6.0):
                    for nacc in (4, 8):
                        f.back(base)
                        if attack(f, sc, d, lat, dalt, dacc, nacc):
                            return True
    f.back(base)
    return False


def hunt_on_the_way(f, P, banned, done, limit=6, detour=24.0):
    """Saucers near the straight way to P, in the order met."""
    a = pos(f.s)
    if f.s["fuel"] < 6000:
        return 0
    cands = []
    for sc in SAUCERS:
        if not alive(f.s, sc) or id(sc) in banned:
            continue
        S = (sc["x"], sc["z"])
        extra = dist(a, S) + dist(S, P) - dist(a, P)
        if extra <= detour and dist(a, S) > 4 and dist(S, P) > 10:
            cands.append((dist(a, S), sc))
    kills = 0
    for _, sc in sorted(cands, key=lambda c: c[0])[:limit]:
        if f.s["fuel"] < 5000 or not alive(f.s, sc) or f.s["mode"] == F.CRASHED:
            continue
        a = pos(f.s)
        S = (sc["x"], sc["z"])
        if try_hunt(f, sc, unit(rel(a, S))):
            kills += 1
            done.append(id(sc))
    return kills


# ------------------------------------------------------------------ the whole demo
def plan(hunt=True, log=print):
    f = Flight()
    here = 0
    visited = {0}
    order = []
    while len(visited) < 1 + PADS:
        left = [i for i in range(9) if i not in visited]
        nxt = min(left, key=lambda i: dist(pad_centre(here)[0], pad_centre(i)[0]))
        order.append(nxt)
        visited.add(nxt)
        here = nxt
    here = 0
    for nxt in order:
        t0 = len(f.sticks)
        P, ph = pad_centre(nxt)
        leg = f.mark()
        banned, kills = set(), 0
        for attempt in range(10):                           # a hunt that spoils the flight on is dropped
            f.back(leg)
            done = []
            for _ in range(36):                              # straight up from the pad
                f.tick(FIRE)
            if f.s["mode"] == F.CRASHED:
                raise RuntimeError("crashed on takeoff from pad %d" % here)
            kills = hunt_on_the_way(f, P, banned, done) if hunt and attempt < 9 else 0
            if f.s["mode"] != F.CRASHED and land(f, nxt):
                break
            if not done:
                raise RuntimeError("no landing on pad %d (mode %d)" % (nxt, f.s["mode"]))
            banned.add(done[-1])
        else:
            raise RuntimeError("no way to pad %d" % nxt)
        while f.s["fuel"] < F.FUEL_MAX - 64:                  # a pad refills the tank
            f.tick(0)
        log("pad %d -> %d: %d ticks, %d saucers, fuel %d, score %d" % (here, nxt, len(f.sticks) - t0, kills,
                                                                          f.s["fuel"] >> 8, f.s["score"]))
        here = nxt
    assert bin(f.s["visited"]).count("1") == 1 + PADS, bin(f.s["visited"])
    return f


def cut(sticks):
    """The sticks up to the landing on the last of PADS pads, and REST ticks on it."""
    s = G.start()
    for n, joy in enumerate(sticks):
        s = G.tick(s, joy)
        assert s["lives"] == G.start()["lives"], "the tape crashes at tick %d" % n
        if bin(s["visited"]).count("1") == 1 + PADS:
            break
    else:
        raise RuntimeError("the tape does not reach %d pads" % PADS)
    for _ in range(REST):
        s = G.tick(s, 0)
    assert s["mode"] == F.LANDED, s["mode"]
    return list(sticks[:n + 1]) + [0] * REST, s


def decode(tape):
    return [tape[i] for i in range(0, len(tape), 2) for _ in range(tape[i + 1])]


def encode(sticks):
    out = bytearray()
    i = 0
    while i < len(sticks):
        j = i
        while j < len(sticks) and sticks[j] == sticks[i] and j - i < 255:
            j += 1
        out += bytes([sticks[i], j - i])
        i = j
    return bytes(out)


def main():
    hunt = "--nohunt" not in sys.argv
    path = os.path.join(HERE, "demo.tape" if hunt else "demo_nohunt.tape")
    sticks, s = cut(decode(open(path, "rb").read()) if "--cut" in sys.argv else plan(hunt).sticks)
    tape = encode(sticks)
    print("%d ticks (%.0f s at 50 a second), %d tape bytes, score %d, lives %d" % (
        len(sticks), len(sticks) / 50.0, len(tape), s["score"], s["lives"]))
    with open(path, "wb") as out:
        out.write(tape)
    print("written", path)


if __name__ == "__main__":
    main()
