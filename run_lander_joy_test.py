"""Fly the TEST build of lander.asm (JOY=1) in py65 with a scripted joystick and
compare it with ref/lander.py: camera state, corners, bitmap and screen RAM in every
frame. View "d", 5 rows cut at the bottom, colours per cell.

    python run_lander_joy_test.py            the flight and the self test
    python run_lander_joy_test.py --budget   cycles over random places and heights
"""
import random
import sys

import run_lander_test as LT

L, R, T = LT.L, LT.R, LT.T
GRID = (12, 12)
UP, DOWN, LEFT, RIGHT, FIRE = L.JOY_UP, L.JOY_DOWN, L.JOY_LEFT, L.JOY_RIGHT, L.JOY_FIRE

# (frames, joystick bits[, camera position to jump to])
FLIGHT = [
    (8, 0), (40, UP), (30, UP | RIGHT), (30, RIGHT), (24, 0),
    (50, DOWN), (20, DOWN | LEFT), (30, LEFT),
    (35, FIRE | DOWN), (30, UP), (20, LEFT | UP),           # down to the lowest
    (65, FIRE | UP), (30, UP), (20, FIRE | UP | RIGHT),     # up to the highest
    (10, UP | DOWN), (10, LEFT | RIGHT),                    # opposite directions
    (30, DOWN | LEFT, (100, 40)), (30, UP | RIGHT, (65500, 65500)),     # wrap
]


def setup():
    cy, camh, _ = L.VIEWS["d"]
    LT.gen_lander.setup(GRID[0], GRID[1], cy, camh, fogrows=2, cutrows=5)
    L.check_bounds()


def build(name):
    return LT.build(name, GRID[0], GRID[1], CELLS=1, JOY=1)


def word(machine, name):
    a = machine.labels[name]
    return machine.mem[a] | machine.mem[a + 1] << 8


def state(machine):
    signed = lambda v: v - 256 if v >= 128 else v
    mem, lb = machine.mem, machine.labels
    return {"x": word(machine, "camx"), "z": word(machine, "camz"), "h": mem[lb["camhv"]],
            "vx": signed(mem[lb["velx"]]), "vz": signed(mem[lb["velz"]])}


def poke(machine, x, z):
    for name, v in (("camx", x), ("camz", z)):
        a = machine.labels[name]
        machine.mem[a], machine.mem[a + 1] = v & 255, v >> 8


def to_loop(machine):
    """Stop at main_loop (run_to() from main_loop itself would draw a whole frame)."""
    if machine.mpu.pc != machine.labels["main_loop"]:
        machine.run_to(machine.labels["main_loop"])


def run_frame(machine, joy):
    to_loop(machine)
    machine.mem[machine.labels["joyinj"]] = 0xFF ^ joy
    return machine.run_to(machine.labels["frame_done"])


def check(machine, cam, n):
    """Compare the frame just drawn with the reference camera cam."""
    mem = machine.mem
    got = state(machine)
    if got != cam:
        raise AssertionError("frame %d: camera differs\n got  %s\n want %s" % (n, got, cam))
    sx, sy = L.corners(cam["x"], cam["z"], cam["h"])
    if LT.corners(machine) != [sx, sy]:
        raise AssertionError("frame %d: corners differ" % n)
    img, cls, _ = L.render_at(cam["x"], cam["z"], cam["h"])
    want = bytes(R.to_bitmap(img))
    base = mem[T.BACKHI] << 8
    if bytes(mem[base:base + 8000]) != want:
        raise AssertionError(T.diff_report("frame %d" % n, bytes(mem[base:base + 8000]), want))
    back = LT.SCREENS[1 if mem[T.BACKHI] == 0xE0 else 0]
    machine.screens[back] = L.cells(cls)
    for a in LT.SCREENS:
        if list(mem[a:a + 1000]) != machine.screens[a]:
            raise AssertionError("frame %d: screen RAM $%04x differs" % (n, a))
    return want


def flight(machine, script):
    cam = L.camera_start()
    cycles, images, heights, n = [], set(), set(), 0
    for segment in script:
        frames, joy = segment[0], segment[1]
        if len(segment) > 2:
            x, z = segment[2]
            cam.update(x=x, z=z)
            to_loop(machine)
            poke(machine, x, z)
        for _ in range(frames):
            cycles.append(run_frame(machine, joy))
            cam = L.camera_step(cam, joy)
            images.add(check(machine, cam, n))
            heights.add(cam["h"])
            n += 1
    return n, cycles, images, heights


def selftest():
    print("self test: broken joystick mapping and drag, expect mismatches")
    for what, label, offset, value in (("up/down mapping", "zbits", 1, 1), ("drag", "aneg", 2, 2)):
        m = build("lander_joy_broken")
        a = m.labels[label] + offset
        assert m.mem[a] != value
        m.mem[a] = value
        try:
            flight(m, [(10, UP), (4, 0), (10, LEFT), (8, 0)])
        except AssertionError as e:
            print("    %s detected: %s" % (what, str(e).splitlines()[0]))
            continue
        raise AssertionError("%s still passes: the test is vacuous" % what)


def budget(per_height):
    print("budget: %d random places per camera height, V2 (cycles only)" % per_height)
    machine = build("lander_joy_budget")
    rnd = random.Random(1)
    places = [(rnd.randrange(65536), rnd.randrange(65536)) for _ in range(per_height)]
    for h in (L.CAMH_MIN, 140, L.CAMH, 200, L.CAMH_MAX):
        cycles = []
        for x, z in places:
            to_loop(machine)
            poke(machine, x, z)
            machine.mem[machine.labels["camhv"]] = h
            machine.mem[machine.labels["velx"]] = machine.mem[machine.labels["velz"]] = 0
            cycles.append(run_frame(machine, 0))
        worst = max(cycles)
        print("    height %3d: avg %6d max %6d  load of the worst at 48x %.0f %%, at 64x %.0f %% (PAL)"
              % (h, sum(cycles) // len(cycles), worst,
                 100 * worst / (48 * T.PAL_FRAME), 100 * worst / (64 * T.PAL_FRAME)), flush=True)


def main():
    setup()
    if "--budget" in sys.argv:
        budget(120)
        return
    machine = build("lander_joy_test")
    n, cycles, images, heights = flight(machine, FLIGHT)
    assert len(images) > n // 2 and min(heights) == L.CAMH_MIN and max(heights) == L.CAMH_MAX, \
        "the flight does not move enough: the test is vacuous"
    print("%d frames: camera, corners, pixels and screen RAM exact; %d distinct images, height %d..%d"
          % (n, len(images), min(heights), max(heights)))
    LT.report(cycles)
    selftest()
    print("OK")


if __name__ == "__main__":
    main()
