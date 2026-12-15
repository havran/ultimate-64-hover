"""Fly the TEST build of lander.asm (FLY=1) in py65 and compare it with
ref/lander_fly.py in every frame: position, velocities, height, heading, tilt and
mode, camera height, sprite height, corners, bitmap, screen RAM and the sprites.

    python run_fly_test.py

The script takes off, lands, flies in every direction, hits the ceiling, the sea,
hills and the pad in every wrong way, and starts again after a crash.
"""
import run_craft_test as CT
import lander as L
import lander_fly as F
import lander_objects as OB
import lander_panel as PN
import lander_plume as PL
import lander_radar as RD
import lander_ship as SH

LT, R, T, JT = CT.LT, CT.R, CT.T, CT.JT
UP, DOWN, LEFT, RIGHT, FIRE = CT.UP, CT.DOWN, CT.LEFT, CT.RIGHT, CT.FIRE

FIELDS = (("x", None), ("z", None), ("alt", "f_alt"), ("vx", "f_vx"), ("vz", "f_vz"), ("vy", "f_vy"),
          ("yaw", "c_yaw"), ("tilt", "c_tilt"), ("mode", "f_mode"), ("timer", "f_timer"))


def build(name):
    return CT.build(name, FLY=1)


def state(m):
    mem, lb = m.mem, m.labels
    word = lambda a: mem[a] | mem[a + 1] << 8
    s = {"x": word(lb["camx"]) << 8 | mem[lb["f_xfrac"]], "z": word(lb["camz"]) << 8 | mem[lb["f_zfrac"]],
         "alt": word(lb["f_alt"])}
    for k in ("vx", "vz", "vy"):
        v = word(lb["f_" + k])
        s[k] = v - 65536 if v >= 32768 else v
    for k, label in (("yaw", "c_yaw"), ("tilt", "c_tilt"), ("mode", "f_mode"), ("timer", "f_timer")):
        s[k] = mem[lb[label]]
    s["fuel"] = word(lb["f_fuel"])
    s["score"] = int("".join(str(d) for d in mem[lb["f_score"]:lb["f_score"] + 5]))
    s["armed"] = mem[lb["f_armed"]]
    s["blink"] = mem[lb["f_blink"]]
    plume = []
    for i in range(PL.NP):
        x, y, vx, vy, age = (mem[lb[n] + i] for n in ("pl_x", "pl_y", "pl_vx", "pl_vy", "pl_age"))
        plume.append((x, y, vx - 256 if vx > 127 else vx, vy - 256 if vy > 127 else vy, age) if age else PL.DEAD)
    s["plume"], s["rng"] = tuple(plume), mem[lb["pl_rng"]]
    return s


def poke(m, s):
    """Write the whole state s into the machine."""
    mem, lb = m.mem, m.labels

    def put(label, value, n):
        for i in range(n):
            mem[lb[label] + i] = value >> (8 * i) & 255
    put("camx", s["x"] >> 8, 2)
    put("camz", s["z"] >> 8, 2)
    put("f_xfrac", s["x"], 1)
    put("f_zfrac", s["z"], 1)
    for k in ("alt", "vx", "vz", "vy"):
        put("f_" + k, s[k], 2)
    for k, label in (("yaw", "c_yaw"), ("tilt", "c_tilt"), ("mode", "f_mode"), ("timer", "f_timer"),
                     ("armed", "f_armed"), ("blink", "f_blink")):
        put(label, s[k], 1)
    put("f_fuel", s["fuel"], 2)
    put("pl_rng", s["rng"], 1)
    for i, (x, y, vx, vy, age) in enumerate(s["plume"]):
        for n, v in (("pl_x", x), ("pl_y", y), ("pl_vx", vx), ("pl_vy", vy), ("pl_age", age)):
            mem[lb[n] + i] = v & 255
    for i, ch in enumerate("%05d" % s["score"]):
        mem[lb["f_score"] + i] = int(ch)


def check(m, s, n):
    mem, lb = m.mem, m.labels
    got = state(m)
    if got != s:
        raise AssertionError("frame %d: state differs\n got  %s\n want %s" % (n, got, s))
    img, cls, camh, below = F.render(s)
    for name, value in (("c_camh", camh), ("f_below", below), ("c_spry", SH.sprite_y(below))):
        if mem[lb[name]] != value:
            raise AssertionError("frame %d: %s is %d, want %d" % (n, name, mem[lb[name]], value))
    if LT.corners(m) != list(L.corners(F.cam_x(s), F.cam_z(s), camh)):
        raise AssertionError("frame %d: corners differ" % n)
    pbits, pscreen = PN.panel(s)
    want = bytes(R.to_bitmap(img))
    assert len(want) == 8000 and not any(want[6400:]), "the landscape must leave the panel rows alone"
    want = want[:6400] + pbits
    base = mem[T.BACKHI] << 8
    if bytes(mem[base:base + 8000]) != want:
        raise AssertionError(T.diff_report("frame %d" % n, bytes(mem[base:base + 8000]), want))
    back = LT.SCREENS[1 if mem[T.BACKHI] == 0xE0 else 0]
    m.screens[back] = L.cells(cls)[:800] + pscreen
    for a in LT.SCREENS:
        if list(mem[a:a + 1000]) != m.screens[a]:
            raise AssertionError("frame %d: screen RAM $%04x differs" % (n, a))
    want_s = SH.sprite_bytes(SH.sprite_canvas(s["yaw"], s["tilt"], below))
    base = ((mem[T.BACKHI] & 0x80) | 0x45) << 8         # the exhaust, sprites 4 to 7
    if bytes(mem[base:base + 256]) != SH.sprite_bytes(PL.canvas(s["plume"])):
        raise AssertionError("frame %d: exhaust sprites differ (%d particles)"
                             % (n, sum(1 for p in s["plume"] if p[4])))
    got_s = CT.sprites(m)
    if got_s != want_s:
        raise AssertionError("frame %d (yaw %d tilt %d below %d): sprites differ in %d bytes"
                             % (n, s["yaw"], s["tilt"], below, sum(a != b for a, b in zip(got_s, want_s))))


def pad_mark(s):
    """Where the radar shows the pad: inside the window, or which edge the dot is on."""
    ctx, ctz = F.craft_tile(s)
    ri = (RD.PADCX - (((ctx >> 2) - 4) & 15) * 4) & 63
    rj = (ctz + RD.PADK) & 63
    return ("in" if ri < 32 else "right" if ri < 48 else "left",
            "in" if rj < RD.ROWS else "bottom" if rj < 42 else "top")


class Flight:
    def __init__(self, machine):
        self.m, self.s, self.n = machine, F.fly_start(), 0
        self.cycles, self.events, self.yaws, self.belows = [], [], set(), set()
        self.top = 0
        self.pad_marks = set()

    def run(self, joy, frames, until=None):
        """joy: bits, or a function of the state. Stops early when until(state) holds."""
        for _ in range(frames):
            bits = joy(self.s) if callable(joy) else joy
            self.cycles.append(JT.run_frame(self.m, bits))
            before, self.s = self.s["mode"], F.fly_step(self.s, bits)
            check(self.m, self.s, self.n)
            if self.s["mode"] != before:
                self.events.append((self.n, before, self.s["mode"]))
            self.n += 1
            self.yaws.add(self.s["yaw"])
            self.belows.add(F.view(self.s)[1])
            self.top = max(self.top, self.s["alt"] >> 8)
            self.pad_marks.add(pad_mark(self.s))
            if until and until(self.s):
                return

    def place(self, **changes):
        """Change the state (reference and machine) before the next frame."""
        self.s = dict(self.s, **changes)
        JT.to_loop(self.m)
        poke(self.m, self.s)

    def over_pad(self, height, **changes):
        """Stand height (8.8) over the pad, flying."""
        start = F.fly_start()
        self.place(x=start["x"], z=start["z"], alt=F.STARTALT + height, mode=F.FLYING, timer=0,
                   vx=changes.pop("vx", 0), vz=changes.pop("vz", 0), vy=changes.pop("vy", 0),
                   yaw=changes.pop("yaw", 0), tilt=changes.pop("tilt", 0), **changes)

    def expect(self, mode, what):
        assert self.s["mode"] == mode, "%s: mode %d, want %d (frame %d, %s)" % (what, self.s["mode"], mode,
                                                                            self.n, self.s)


def scripted(machine):
    f = Flight(machine)
    brake = lambda s: FIRE if s["vy"] < -120 else 0
    landed = lambda s: s["mode"] == F.LANDED
    crashed = lambda s: s["mode"] == F.CRASHED

    f.run(0, 8)
    f.expect(F.LANDED, "standing on the pad")
    xz = (f.s["x"], f.s["z"])
    f.run(UP | RIGHT, 12)                               # the stick alone does not slide it
    f.expect(F.LANDED, "stick on the ground")
    assert (f.s["x"], f.s["z"]) == xz and f.s["tilt"] > 0, "slid on the ground"
    f.run(0, 10)
    f.run(FIRE, 25)
    f.expect(F.FLYING, "take off")
    f.run(FIRE, 25)
    assert f.s["armed"] == 1, "not high enough to count"
    f.run(brake, 200, until=landed)
    f.expect(F.LANDED, "gentle hop")
    assert f.s["score"] == F.LAND_SCORE and f.s["armed"] == 0, "no score for the landing"
    f.run(FIRE, 6)                                      # a hop too low to count
    f.run(brake, 200, until=landed)
    f.expect(F.LANDED, "low hop")
    assert f.s["score"] == F.LAND_SCORE, "scored for a low hop"
    f.place(fuel=1000)                                  # refuelling on the pad, up to the top
    f.run(0, 5)
    assert f.s["fuel"] == 1000 + 5 * F.REFUEL
    f.place(fuel=F.FUEL_MAX - 20)
    f.run(0, 3)
    assert f.s["fuel"] == F.FUEL_MAX
    f.run(FIRE, 45)
    for d in (UP, UP | RIGHT, RIGHT, DOWN | RIGHT, DOWN, DOWN | LEFT, LEFT, UP | LEFT, UP):
        f.run(FIRE | d, 10)
        f.run(d, 5)
    f.run(FIRE, 130)                                    # to the ceiling
    assert f.top == F.ALT_MAX, "no ceiling"
    f.run(0, 250, until=crashed)                        # fall from there
    f.expect(F.CRASHED, "falling")
    f.run(FIRE | UP, F.CRASH_FRAMES)                    # the stick does nothing now
    f.expect(F.LANDED, "start again")

    f.over_pad(40 * 256)
    f.run(UP, 20)                                       # in the air the stick alone flies it
    assert f.s["vz"] > 500 and f.s["vy"] < 0, "no sideways thrust without fire"
    f.over_pad(40 * 256, fuel=F.FUEL_MAX)               # what a second of each kind of push costs
    f.run(FIRE, 10)
    assert f.s["fuel"] == F.FUEL_MAX - 10 * F.FUEL_BURN, f.s["fuel"]
    f.over_pad(40 * 256, fuel=F.FUEL_MAX)
    f.run(UP, 10)
    assert f.s["fuel"] == F.FUEL_MAX - 10 * F.SIDE_BURN, f.s["fuel"]
    assert sum(1 for p in f.s["plume"] if p[4]) > 5, "no exhaust"
    f.over_pad(128, vy=-150)
    f.run(0, 3)
    f.expect(F.LANDED, "soft touch")
    f.over_pad(128, vy=-150, score=99900, armed=1)      # the score wraps round at 100000
    f.run(0, 3)
    f.expect(F.LANDED, "soft touch with a score")
    assert f.s["score"] == 0, f.s["score"]
    f.over_pad(60 * 256, fuel=3 * F.FUEL_BURN + 2)      # the tank runs dry: the engine dies
    f.run(FIRE | UP, 300, until=crashed)
    f.expect(F.CRASHED, "empty tank")
    assert f.s["fuel"] == 0 and f.s["score"] == 0
    f.run(FIRE, F.CRASH_FRAMES)
    f.expect(F.LANDED, "start again")
    assert f.s["fuel"] == F.FUEL_MAX, "a new start has a full tank"
    f.over_pad(128, vy=-150, score=700, armed=1)
    f.run(0, 3)
    f.over_pad(128, vy=-300, score=700, armed=1)        # a crash keeps the score
    f.run(0, 2)
    f.expect(F.CRASHED, "hard touch with a score")
    f.run(0, F.CRASH_FRAMES)
    assert f.s["score"] == 700 and f.s["armed"] == 0, f.s["score"]
    f.over_pad(128, vy=-300)
    f.run(0, 2)
    f.expect(F.CRASHED, "hard touch")
    f.run(0, F.CRASH_FRAMES)
    f.over_pad(128, vy=-150, vx=700)
    f.run(0, 2)
    f.expect(F.CRASHED, "sliding sideways")
    f.run(0, F.CRASH_FRAMES)
    f.over_pad(128, vy=-150, vz=-700)
    f.run(0, 2)
    f.expect(F.CRASHED, "sliding backwards")
    f.run(0, F.CRASH_FRAMES)
    f.over_pad(128, vy=-150, tilt=16, yaw=64)
    f.run(RIGHT, 2)
    f.expect(F.CRASHED, "tilted")
    f.run(0, F.CRASH_FRAMES)
    if OB.ENABLED:
        object_hits(f)
    for name, want in (("hills", lambda g: g >= 70), ("sea", lambda g: g == 0)):
        x, z = high_or_low(want)
        f.place(x=x << 8 | 77, z=z << 8 | 200, alt=(SH.ground(x, z, 0, SH.SHIPZ) + F.GEAR) * 256 + 400,
                mode=F.FLYING, timer=0, vx=0, vz=0, vy=-150, yaw=0, tilt=0)
        f.run(0, 60, until=crashed)
        f.expect(F.CRASHED, name)
        f.run(0, F.CRASH_FRAMES)
    for dx in (-36, 0, 36):                             # the radar's pad dot, all round the pad
        for dz in (-36, 0, 36):
            f.place(x=((RD.PADCX + dx) & 63) << 16 | 0x4000, z=((RD.PADCZ + dz - 3) & 63) << 16 | 0x9000,
                    alt=150 * 256, vx=0, vz=0, vy=0, mode=F.FLYING, yaw=0, tilt=0)
            f.run(0, 6)
    f.place(x=(65530 << 8), z=(65530 << 8), alt=120 * 256, vx=4000, vz=4000, vy=0, mode=F.FLYING,
            yaw=32, tilt=16)
    f.run(FIRE | UP | RIGHT, 30)                        # across the wrap of the map
    f.place(x=(40 << 8), z=(40 << 8), alt=120 * 256, vx=-4000, vz=-4000, vy=0, mode=F.FLYING,
            yaw=160, tilt=16)
    f.run(FIRE | DOWN | LEFT, 30)
    return f


def object_tile(kind):
    for z in range(L.MAPN):
        for x in range(L.MAPN):
            if OB.OMAP[z][x] == kind:
                return x, z
    raise AssertionError("no object of kind %d" % kind)


def object_hits(f):
    """Flying into the objects: inside the footprint the floor is the object's top, at its
    edge and just outside it is the ground. Every kind, both edges of both axes."""
    for kind in OB.ALL:
        tx, tz = object_tile(kind)
        m, h = OB.margin(kind), OB.SPEC[kind]["height"]

        def put(fx, fz, over, vy):
            """Over tile (tx, tz) at (fx, fz), `over` units above the object's top (or the ground)."""
            x = ((tx * L.T + fx) * 8) & 0xFFFF
            z = ((tz * L.T + fz - F.SHIPREL) * 8) & 0xFFFF
            ground = SH.ground(x, z, 0, SH.SHIPZ)
            f.place(x=x << 8, z=z << 8, alt=(ground + F.GEAR + over) * 256 + 100, vx=0, vz=0, vy=vy,
                    mode=F.FLYING, timer=0, yaw=0, tilt=0)
            return ground

        for fx, fz, inside in ((16, 16, True), (m, m, True), (L.T - m, L.T - m, True), (m, 16, True),
                               (16, L.T - m, True), (m - 1, 16, False), (16, m - 1, False),
                               (L.T - m + 1, 16, False), (16, L.T - m + 1, False)):
            g = put(fx, fz, h if inside else 6, -150)
            f.run(0, 4)
            if inside:
                f.expect(F.CRASHED, "kind %d inside (%d, %d)" % (kind, fx, fz))
                assert (f.s["alt"] >> 8) >= g + F.GEAR + h, "crashed into the ground, not the object"
            else:
                f.expect(F.FLYING, "kind %d outside (%d, %d)" % (kind, fx, fz))
        put(16, 16, h + 6, 0)                           # over the roof: no touch
        f.run(0, 2)
        f.expect(F.FLYING, "kind %d over the top" % kind)
        f.run(0, 60, until=lambda s: s["mode"] == F.CRASHED)
        f.expect(F.CRASHED, "kind %d, falling on the roof" % kind)


def high_or_low(want):
    import random
    rnd = random.Random(3)
    while True:
        x, z = rnd.randrange(65536), rnd.randrange(65536)
        if want(SH.ground(x, z, 0, SH.SHIPZ)):
            return x, z


def selftest():
    print("self test: broken gravity, steering, fuel burn, font, exhaust, radar map and object shades, expect mismatches")
    for what, label, offset, old, new in (("gravity", "fnothrust", 5, F.GRAVITY, F.GRAVITY + 1),
                                          ("steering", "c_dir", 1, 0, 128),
                                          ("fuel burn", "fburn", 1, F.FUEL_BURN, F.FUEL_BURN + 1),
                                          ("font", "p_font", 8 * 5 + 1, 0xA8, 0xA0),
                                          ("exhaust", "p_jx", 1, 1, 2),
                                          ("radar map", "rmap", 44 * 16 + 8, RD.RMAP[44 * 16 + 8],
                                           RD.RMAP[44 * 16 + 8] ^ 0x30),
                                          ("box shade", "fc_level", 0, OB.SPEC[OB.BOX]["front"], OB.SPEC[OB.BOX]["front"] + 1),
                                          ("tree shade", "fc_level", 11, OB.SPEC[OB.TREE]["front"],
                                           OB.SPEC[OB.TREE]["front"] + 1),
                                          ("object height", "okh", OB.TALL, 128, 120),
                                          ("object margin", "fo_wide", 1, 2, 3),
                                          ("tall tower margin", "fo_m", -5, 8, 9)):
        m = build("fly_broken")
        a = m.labels[label] + offset
        assert m.mem[a] == old, (what, m.mem[a])
        m.mem[a] = new
        try:
            if what.startswith("object") or what.startswith("tall"):
                object_hits(Flight(m))
            else:
                Flight(m).run(FIRE | UP, 20)
        except AssertionError as e:
            print("    %s detected: %s" % (what, str(e).splitlines()[0]))
            continue
        raise AssertionError("%s still passes: the test is vacuous" % what)


def main():
    JT.setup()
    f = scripted(build("fly_test"))
    landings = sum(new == F.LANDED and old == F.FLYING for _, old, new in f.events)
    crashes = sum(new == F.CRASHED for _, old, new in f.events)
    restarts = sum(old == F.CRASHED for _, old, new in f.events)
    assert landings >= 2 and crashes >= 7 and restarts >= 7 and len(f.yaws) == 32 and len(f.belows) > 20, \
        "the flight does not cover enough: %s" % ((landings, crashes, restarts, len(f.yaws), len(f.belows)),)
    print("%d frames exact; %d landings, %d crashes, %d new starts, %d headings, craft %d..%d below the camera"
          % (f.n, landings, crashes, restarts, len(f.yaws), min(f.belows), max(f.belows)))
    kinds = {k for k, _, _ in OB.SEEN}
    foggy = {k for k, fog, _ in OB.SEEN if not fog}
    faces = {(OB.SPEC[k]["shape"], len(t)) for k, _, t in OB.SEEN}
    assert set(OB.KINDS) <= kinds and len(foggy) >= 3 and \
        {(OB.BOXSHAPE, 2), (OB.BOXSHAPE, 3), (OB.PYRSHAPE, 2), (OB.PYRSHAPE, 3)} <= faces, \
        "the flight does not cover the objects: %s" % sorted(OB.SEEN)
    print("objects: %d combinations of kind, fog and visible faces drawn; kinds %s, (shape, faces) %s"
          % (len(OB.SEEN), sorted(kinds), sorted(faces)))
    assert len(f.pad_marks) >= 7 and ("in", "in") in f.pad_marks, "radar not covered: %s" % sorted(f.pad_marks)
    print("radar: the pad was seen %d ways (inside, or on an edge/corner): %s"
          % (len(f.pad_marks), ", ".join("%s/%s" % m for m in sorted(f.pad_marks))))
    LT.report(f.cycles)
    selftest()
    print("OK")


if __name__ == "__main__":
    main()
