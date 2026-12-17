"""Upload and run mega/proto.prg on the Ultimate, or change its timing from here (DMA writes).

    python mega\\run.py                      switch the Turbo Control setting, run mega\\proto.prg, read $D031
    python mega\\run.py set x0=976 line=3973 frac=128      p_x0, p_line (16 bit), p_frac (8 bit) of the running program
    python mega\\run.py get                  the three values now
    python mega\\run.py ships                build the 3D scene (ships.asm), run it, measure frames a second
    python mega\\run.py bars 6 2             wide: timing bar, colour of phase 1 and of phase 2 (bars 0 0: off)
    python mega\\run.py land                 build the landscape with the craft (land.asm), run, measure
    python mega\\run.py land go              ... and past its start screen (PAL or NTSC, detected)
    python mega\\run.py joy up right         land: hold these directions (up down left right e fire); joy: let go
    python mega\\run.py wide                 build the 3D scene in 320 x 152 hires, one buffer (wide.asm), run, measure
    python mega\\run.py shires               build the 3D scene in 256 x 152 hires (shires.asm), run, measure
    python mega\\run.py hold 2               shires: video frames a picture at least (1: up to 50 Hz, 2: 25 Hz)
    python mega\\run.py hires                build the 320 x 152 test picture (hires.asm) and run it
    python mega\\run.py phase 9              hires: move it by single cycles, 0 .. 15 (8 at the start)
    python mega\\run.py bar 2                while rendering, colour the border around the picture (0: off)
The password is read like in capture.py and never printed."""
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import capture  # noqa: E402

IP = "192.168.1.228"
PW = capture.password()


def call(path, method="GET", data=None):
    r = urllib.request.Request("http://%s/v1/%s" % (IP, path), method=method, data=data)
    if PW:
        r.add_header("X-Password", PW)
    if data is not None:
        r.add_header("Content-Type", "application/octet-stream")
    return urllib.request.urlopen(r, timeout=30).read()


def labels():
    out = {}
    for line in open(os.path.join(HERE, "proto.lbl")):
        m = re.match(r"\s*(\w+)\s*=\s*\$([0-9a-fA-F]+)", line)
        if m:
            out[m.group(1)] = int(m.group(2), 16)
    return out


def peek(addr, n=1):
    return call("machine:readmem?address=%X&length=%d" % (addr, n))


def poke(addr, data):
    call("machine:writemem?address=%X&data=%s" % (addr, data.hex()), "PUT")


def values():
    lb = labels()
    x0 = int.from_bytes(peek(lb["p_x0"], 2), "little")
    line = int.from_bytes(peek(lb["p_line"], 2), "little")
    frac = peek(lb["p_frac"])[0]
    return x0, line, frac


def rates(seconds=5.0):
    """(pictures, video frames) a second of ships.asm: the counters at $0003 and $0009, modulo 256."""
    last, t0 = (peek(3)[0], peek(9)[0]), time.time()
    total = [0, 0]
    while time.time() - t0 < seconds:
        time.sleep(0.5)
        now = (peek(3)[0], peek(9)[0])
        total = [total[i] + (now[i] - last[i]) % 256 for i in (0, 1)]
        last = now
    took = time.time() - t0
    return total[0] / took, total[1] / took


def ships():
    sys.path.insert(0, os.path.dirname(HERE))
    import subprocess
    import gen_mega
    gen_mega.main()
    prg = os.path.join(HERE, "ships.prg")
    subprocess.run([os.path.join(os.path.dirname(HERE), "tools", "64tass", "64tass.exe"), "-a", "-q",
                    os.path.join(HERE, "ships.asm"), "-o", prg, "-l", os.path.join(HERE, "ships.lbl")], check=True)
    main([prg])
    print("in step with the display: %.1f pictures a second, %.1f video frames a second" % rates())
    poke(0x78, b"\x01")
    time.sleep(1)
    print("not waiting:              %.1f pictures a second (%.1f video frames)" % rates())
    poke(0x78, b"\x00")


def shires():
    sys.path.insert(0, os.path.dirname(HERE))
    import test_shires
    test_shires.assemble("shires")
    main([os.path.join(HERE, "shires.prg")])
    print("in step with the display: %.1f pictures a second, %.1f video frames a second" % rates())
    poke(0x78, b"\x01")
    time.sleep(1)
    print("not waiting:              %.1f pictures a second (%.1f video frames)" % rates())
    poke(0x78, b"\x00")


def wide():
    sys.path.insert(0, os.path.dirname(HERE))
    import test_wide
    test_wide.assemble("wide")
    main([os.path.join(HERE, "wide.prg")])
    # no "not waiting" figure here: with one buffer the display would catch rows just cleared
    print("in step with the display: %.1f pictures a second, %.1f video frames a second" % rates())


def land(go=False):
    sys.path.insert(0, os.path.dirname(HERE))
    import test_land
    lb = test_land.assemble("land")[1]
    main([os.path.join(HERE, "land.prg")])
    if not go:
        print("waiting for SPACE on the start screen (run.py land go: past it from here)")
        return
    poke(lb["st_go"], b"\x01")
    time.sleep(4)
    print("in step with the display: %.1f pictures a second, %.1f video frames a second" % rates())


def joy(names):
    """Press joystick directions in land.asm: 0 bits in its joyinj byte."""
    bits = {"up": 1, "down": 2, "left": 4, "right": 8, "e": 16, "fire": 32}     # e: the engine's key
    mask = 0
    for name in names:
        mask |= bits[name]
    for line in open(os.path.join(HERE, "land.lbl")):
        key, _, value = line.partition("=")
        if key.strip() == "joyinj":
            poke(int(value.strip()[1:], 16), bytes([~mask & 0xFF]))
            return
    sys.exit("build first: python mega\\run.py land")


def main(argv):
    if argv and argv[0] == "land":
        return land("go" in argv[1:])
    if argv and argv[0] == "joy":
        return joy(argv[1:])
    if argv and argv[0] == "wide":
        return wide()
    if argv and argv[0] == "bars":
        poke(0x13, bytes([int(argv[1])]))
        poke(0x22, bytes([int(argv[2])]))
        return
    if argv and argv[0] == "shires":
        return shires()
    if argv and argv[0] == "hold":
        poke(0x16, bytes([int(argv[1])]))
        return
    if argv and argv[0] == "ships":
        return ships()
    if argv and argv[0] == "hires":
        import test_hires                   # builds the picture and the program
        test_hires.build()
        return main([os.path.join(HERE, "hires.prg")])
    if argv and argv[0] == "phase":
        poke(0x39, bytes([int(argv[1]) & 15]))
        return
    if argv and argv[0] == "bar":
        for address in (0xE6, 0x13):            # barcol of ships.asm and of shires.asm
            if address == 0x13 or peek(0x16)[0] == 0:
                poke(address, bytes([int(argv[1])]))
        return
    if argv and argv[0] == "get":
        print("x0=%d line=%d frac=%d" % values())
        return
    if argv and argv[0] == "set":
        lb = labels()
        for a in argv[1:]:
            k, v = a.split("=")
            v = int(v)
            if k == "x0":
                poke(lb["p_x0"], v.to_bytes(2, "little"))
            elif k == "line":
                poke(lb["p_line"], v.to_bytes(2, "little"))
            elif k == "frac":
                poke(lb["p_frac"], bytes([v]))
        print("x0=%d line=%d frac=%d" % values())
        return
    cfg = json.loads(call("configs/" + urllib.parse.quote("U64 Specific Settings")))
    cur = cfg["U64 Specific Settings"].get("Turbo Control")
    if cur is None:
        cfg = json.loads(call("configs/" + urllib.parse.quote("C64 and Cartridge Settings")))
        cur = cfg["C64 and Cartridge Settings"].get("Turbo Control")
        cat = "C64 and Cartridge Settings"
    else:
        cat = "U64 Specific Settings"
    print("Turbo Control:", cur)
    if cur not in ("U64 Turbo Registers", "TurboEnable Bit"):
        call("configs/%s/%s?value=%s" % (urllib.parse.quote(cat), urllib.parse.quote("Turbo Control"),
                                         urllib.parse.quote("U64 Turbo Registers")), "PUT")
        print("-> U64 Turbo Registers")
    prg = argv[0] if argv else os.path.join(HERE, "proto.prg")
    print(call("runners:run_prg", "POST", open(prg, "rb").read()).decode().replace("\n", " "))
    time.sleep(5)
    print("$D031 = $%02X" % peek(0xD031)[0])
    if os.path.basename(prg) == "proto.prg":
        print("x0=%d line=%d frac=%d" % values())


if __name__ == "__main__":
    main(sys.argv[1:])
