"""Fly the TEST build of lander.asm (JOY=1, CRAFT=1) in py65 with a scripted joystick
and compare it with ref/lander_ship.py: camera, heading, tilt, corners, bitmap (with
the shadow), screen RAM and the four sprites of the back buffer, in every frame.

    python run_craft_test.py             the flight, the cycles and the self test
    python run_craft_test.py --budget    cycles over random places, heights and headings
"""
import random
import sys

import run_lander_joy_test as JT
import gen_craft
import lander_ship as SH

LT, L, R, T = JT.LT, JT.L, JT.R, JT.T
UP, DOWN, LEFT, RIGHT, FIRE = JT.UP, JT.DOWN, JT.LEFT, JT.RIGHT, JT.FIRE


def high_ground(want):
    """A camera position with the ground under the craft at least `want` high."""
    rnd = random.Random(2)
    while True:
        x, z = rnd.randrange(65536), rnd.randrange(65536)
        if SH.ground(x, z, 0, SH.SHIPZ) >= want:
            return x, z


def flight_script():
    return [
        (6, 0), (12, UP), (20, UP | RIGHT), (20, RIGHT), (16, DOWN | RIGHT), (16, DOWN),
        (16, DOWN | LEFT), (16, LEFT), (16, UP | LEFT), (10, 0),
        (20, DOWN), (20, UP),                               # turn by half a circle
        (40, FIRE | DOWN), (10, FIRE | DOWN | LEFT),        # down to the lowest
        (16, LEFT, high_ground(75)), (16, UP, high_ground(70)), (8, 0, high_ground(80)),   # over hills
        (65, FIRE | UP), (20, FIRE | UP | RIGHT),           # up to the highest
        (10, UP | DOWN), (10, LEFT | RIGHT),                # opposite directions
        (20, DOWN | LEFT, (100, 40)), (20, UP | RIGHT, (65500, 65500)),     # wrap
    ]


def build(name, **defines):
    gen_craft.main()
    return LT.build(name, 12, 12, CELLS=1, JOY=1, CRAFT=1, **defines)


def sprites(machine):
    base = (machine.mem[T.BACKHI] & 0x80) * 256 + 0x4400
    return bytes(machine.mem[base:base + 256])


def state(machine):
    s = JT.state(machine)
    s["yaw"] = machine.mem[machine.labels["c_yaw"]]
    s["tilt"] = machine.mem[machine.labels["c_tilt"]]
    return s


def check(machine, cam, n):
    mem = machine.mem
    got = state(machine)
    if got != cam:
        raise AssertionError("frame %d: state differs\n got  %s\n want %s" % (n, got, cam))
    img, cls, camh = SH.render_land(cam)
    if mem[machine.labels["c_camh"]] != camh:
        raise AssertionError("frame %d: camera height %d, want %d" % (n, mem[machine.labels["c_camh"]], camh))
    sx, sy = L.corners(cam["x"], cam["z"], camh)
    if LT.corners(machine) != [sx, sy]:
        raise AssertionError("frame %d: corners differ" % n)
    want = bytes(R.to_bitmap(img))
    base = mem[T.BACKHI] << 8
    if bytes(mem[base:base + 8000]) != want:
        raise AssertionError(T.diff_report("frame %d" % n, bytes(mem[base:base + 8000]), want))
    back = LT.SCREENS[1 if mem[T.BACKHI] == 0xE0 else 0]
    machine.screens[back] = L.cells(cls)
    for a in LT.SCREENS:
        if list(mem[a:a + 1000]) != machine.screens[a]:
            raise AssertionError("frame %d: screen RAM $%04x differs" % (n, a))
        if list(mem[a + 1016:a + 1020]) != [16, 17, 18, 19]:
            raise AssertionError("frame %d: sprite pointers at $%04x" % (n, a + 1016))
    want_s = SH.sprite_bytes(SH.sprite_canvas(cam["yaw"], cam["tilt"]))
    got_s = sprites(machine)
    if got_s != want_s:
        bad = [i for i in range(256) if got_s[i] != want_s[i]]
        raise AssertionError("frame %d (yaw %d tilt %d): sprites differ in %d bytes, first %d got $%02x want $%02x"
                             % (n, cam["yaw"], cam["tilt"], len(bad), bad[0], got_s[bad[0]], want_s[bad[0]]))
    return want_s, camh


def flight(machine, script):
    cam = SH.craft_start()
    cycles, sprite_images, yaws, raised, n = [], set(), set(), 0, 0
    for segment in script:
        frames, joy = segment[0], segment[1]
        if len(segment) > 2:
            x, z = segment[2]
            cam.update(x=x, z=z)
            JT.to_loop(machine)
            JT.poke(machine, x, z)
        for _ in range(frames):
            cycles.append(JT.run_frame(machine, joy))
            cam = SH.craft_step(cam, joy)
            data, camh = check(machine, cam, n)
            sprite_images.add(data)
            yaws.add(cam["yaw"])
            raised += camh > cam["h"]
            n += 1
    return n, cycles, sprite_images, yaws, raised


def step_to(machine, label):
    """Run to label, return the cycles spent."""
    return machine.run_to(machine.labels[label])


def parts(machine):
    """Cycles of one frame: (total, craft_setup, craft_draw)."""
    mpu, mem = machine.mpu, machine.mem
    JT.to_loop(machine)
    a = step_to(machine, "craft_setup")
    back = (mem[0x101 + mpu.sp] | mem[0x102 + mpu.sp] << 8) + 1
    setup = machine.run_to(back)
    b = step_to(machine, "craft_draw")
    draw = step_to(machine, "frame_done")
    return a + setup + b + draw, setup, draw


def selftest():
    print("self test: broken steering and broken light, expect mismatches")
    for what, label, offset, value in (("steering", "c_dir", 1, 128), ("light", "c_litpat", 0, 0x55)):
        m = build("craft_broken")
        if what == "light":
            for i in range(256):
                m.mem[m.labels[label] + i] = value
        else:
            assert m.mem[m.labels[label] + offset] != value
            m.mem[m.labels[label] + offset] = value
        try:
            flight(m, [(10, UP), (10, RIGHT)])
        except AssertionError as e:
            print("    %s detected: %s" % (what, str(e).splitlines()[0]))
            continue
        raise AssertionError("%s still passes: the test is vacuous" % what)


def budget(per_height):
    print("budget: %d random places per camera height, random heading, tilt 16 (cycles only)" % per_height)
    machine = build("craft_budget")
    rnd = random.Random(1)
    places = [(rnd.randrange(65536), rnd.randrange(65536), rnd.randrange(32) * 8) for _ in range(per_height)]
    for h in (L.CAMH_MIN, 140, L.CAMH, 200, L.CAMH_MAX):
        got = []
        for x, z, yaw in places:
            JT.to_loop(machine)
            JT.poke(machine, x, z)
            for name, v in (("camhv", h), ("velx", 0), ("velz", 0), ("c_yaw", yaw), ("c_tilt", 16)):
                machine.mem[machine.labels[name]] = v
            machine.mem[machine.labels["joyinj"]] = 0xFF
            got.append(parts(machine))
        total = [g[0] for g in got]
        print("    height %3d: avg %6d max %6d (craft setup max %5d, sprites max %5d); worst at 48x %.0f %%, "
              "64x %.0f %% (PAL)" % (h, sum(total) // len(total), max(total), max(g[1] for g in got),
                                     max(g[2] for g in got), 100 * max(total) / (48 * T.PAL_FRAME),
                                     100 * max(total) / (64 * T.PAL_FRAME)), flush=True)


def main():
    JT.setup()
    if "--budget" in sys.argv:
        budget(60)
        return
    machine = build("craft_test")
    n, cycles, images, yaws, raised = flight(machine, flight_script())
    assert len(images) > 40 and len(yaws) == 32 and raised > 0, \
        "the flight does not turn or climb enough: the test is vacuous (%d, %d, %d)" % (len(images), len(yaws), raised)
    print("%d frames: camera, craft, corners, pixels, screen RAM and sprites exact; %d distinct sprite "
          "images, %d headings, camera raised over hills in %d frames" % (n, len(images), len(yaws), raised))
    LT.report(cycles)
    selftest()
    print("OK")


if __name__ == "__main__":
    main()
