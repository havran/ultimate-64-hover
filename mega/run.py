"""Upload and run mega/proto.prg on the Ultimate, or change its timing from here (DMA writes).

    python mega\\run.py                      switch the Turbo Control setting, run mega\\proto.prg, read $D031
    python mega\\run.py set x0=976 line=3973 frac=128      p_x0, p_line (16 bit), p_frac (8 bit) of the running program
    python mega\\run.py get                  the three values now
The password is read like in capture.py and never printed."""
import json
import os
import re
import sys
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


def main(argv):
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
    import time
    time.sleep(5)
    print("$D031 = $%02X" % peek(0xD031)[0])
    print("x0=%d line=%d frac=%d" % values())


if __name__ == "__main__":
    main(sys.argv[1:])
