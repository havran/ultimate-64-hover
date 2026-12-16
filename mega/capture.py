"""Grab one picture from the Ultimate's video stream and save it as a PNG (no extra packages).

    python mega\\capture.py [out.png] [--ip 192.168.1.228] [--frames 2]

It asks the Ultimate (REST, PUT /v1/streams/video:start?ip=<this PC>:<port>) to send its video here
by UDP, collects the packets of one whole frame (384 x 272 PAL, 4 bits a pixel, VIC colour numbers),
stops the stream and writes the picture. The network password is read like in run_ultimate.ps1
(ULTIMATE_PASSWORD, or .env) and never printed. Needs the PC and the Ultimate in one network.

NOT WORKING YET: firmware 3.15a answers this REST call with "Network Host Resolve Error", so no
picture has been grabbed with it. run.py only uses its password().
"""
import os
import socket
import struct
import sys
import urllib.request
import zlib

# VIC-II colours (Pepto), only to make the picture readable
PALETTE = [(0, 0, 0), (255, 255, 255), (136, 57, 50), (103, 182, 189), (139, 63, 150), (85, 160, 73),
           (64, 49, 141), (191, 206, 114), (139, 84, 41), (87, 66, 0), (184, 105, 98), (80, 80, 80),
           (120, 120, 120), (148, 224, 137), (120, 105, 196), (159, 159, 159)]
W, H, PORT = 384, 272, 11000


def password():
    p = os.environ.get("ULTIMATE_PASSWORD")
    here = os.path.dirname(os.path.abspath(__file__))
    for f in (os.path.join(here, "..", ".env"), r"e:\Retro Gaming\_commodore64_\_ultimate_64_development_\.env"):
        if p or not os.path.exists(f):
            continue
        for line in open(f, encoding="utf-8"):
            if line.strip().startswith("ULTIMATE_PASSWORD"):
                p = line.split("=", 1)[1].strip().strip("\"'")
                break
    return p


def rest(ip, path, pw):
    req = urllib.request.Request("http://%s/v1/%s" % (ip, path), method="PUT")
    if pw:
        req.add_header("X-Password", pw)
    return urllib.request.urlopen(req, timeout=10).read()


def png(path, rows):
    h, w = len(rows), len(rows[0])
    raw = b"".join(b"\0" + bytes(c for px in row for c in PALETTE[px]) for row in rows)

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def grab(ip, frames=2):
    pw = password()
    me = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    me.connect((ip, 80))
    mine = me.getsockname()[0]                       # this PC's address in the network of the Ultimate
    me.close()
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("0.0.0.0", PORT))
    sock.settimeout(5)
    rest(ip, "streams/video:start?ip=%s:%d" % (mine, PORT), pw)
    try:
        lines, done = {}, 0
        while done < frames:
            data = sock.recv(2048)
            if len(data) != 780:
                continue
            seq, frame, line, width, n, bpp, enc = struct.unpack_from("<HHHHBBH", data)
            last = bool(line & 0x8000)
            line &= 0x7FFF
            pix = data[12:]
            for k in range(n):
                row = pix[k * 192:(k + 1) * 192]
                lines[line + k] = [v for b in row for v in (b & 15, b >> 4)]     # low nibble = left pixel
            if last:
                done += 1
                if done < frames:
                    lines = {}
        return [lines.get(y, [0] * W) for y in range(H)]
    finally:
        sock.close()
        try:
            rest(ip, "streams/video:stop", pw)
        except Exception:
            pass


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    ip = "192.168.1.228"
    if "--ip" in sys.argv:
        ip = sys.argv[sys.argv.index("--ip") + 1]
        args = [a for a in args if a != ip]
    out = args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), "grab.png")
    picture = grab(ip)
    png(out, picture)
    print("saved", out, "%d x %d" % (len(picture[0]), len(picture)))
