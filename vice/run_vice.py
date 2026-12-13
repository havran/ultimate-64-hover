"""Check the real VIC-II setup in VICE: autostart the PRG (LOAD + RUN through the
BASIC stub), freeze after frame n, screenshot, compare with the reference.

    python vice/run_vice.py [--ship] [--precalc] [--ntsc] [--nosync] [frame ...]      default frames: 0 1 10

The VICE folder is taken from the VICE_DIR environment variable or the default below.
Screenshots are written next to this script.
"""
import os
import struct
import subprocess
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, ROOT)
import run_test  # noqa: E402
import raster as R  # noqa: E402  (path set up by run_test)

VICE_DIR = os.environ.get("VICE_DIR", r"E:\Retro Gaming\_commodore64_\_emulators_\GTK3VICE-3.10-win64")
X64SC = os.path.join(VICE_DIR, "bin", "x64sc.exe")


def read_png(path):
    """Minimal 8 bit PNG reader (RGB, RGBA or palette). Returns rows of RGB tuples."""
    with open(path, "rb") as f:
        data = f.read()
    at, idat, palette = 8, b"", None
    while at < len(data):
        length, kind = struct.unpack(">I4s", data[at:at + 8])
        body = data[at + 8:at + 8 + length]
        if kind == b"IHDR":
            width, height, depth, ctype = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and body[12] == 0, "unsupported PNG"
        elif kind == b"PLTE":
            palette = [tuple(body[i:i + 3]) for i in range(0, length, 3)]
        elif kind == b"IDAT":
            idat += body
        at += 12 + length
    bpp = {2: 3, 6: 4, 3: 1}[ctype]
    raw = zlib.decompress(idat)
    stride = width * bpp
    prev = bytearray(stride)
    rows = []
    for y in range(height):
        ftype = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if ftype == 1:
                line[i] = (line[i] + a) & 255
            elif ftype == 2:
                line[i] = (line[i] + b) & 255
            elif ftype == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        prev = line
        if ctype == 3:
            rows.append([palette[v] for v in line])
        else:
            rows.append([tuple(line[x * bpp:x * bpp + 3]) for x in range(width)])
    return rows


def screen_image(img, cells):
    """VIC colour number of every hires pixel on screen (cells: colour bytes)."""
    out = []
    for y in range(200):
        line = []
        for x in range(320):
            v = img[y // 2][x // 2]
            byte = cells.get((y // 8) * 40 + x // 8, 0)
            line.append((0, byte >> 4, byte & 15, 1)[v])
        out.append(line)
    return out


def match_palette(pairs):
    """Name of a VICE palette that shows these colour numbers as these RGB values."""
    folder = os.path.join(VICE_DIR, "C64")
    for name in sorted(os.listdir(folder), key=lambda n: n != "colodore.vpl"):
        if name.endswith(".vpl"):
            with open(os.path.join(folder, name)) as f:
                table = [tuple(int(v, 16) for v in line.split()[:3])
                         for line in f if line.strip() and not line.startswith("#")]
            if len(table) == 16 and all(max(abs(a - b) for a, b in zip(table[c], rgb)) <= 2
                                        for c, rgb in pairs.items()):
                return name[:-4]
    return None


def compare(shot, img, cells):
    """Find the display window and compare all 320x200 pixels, colours included."""
    rows = read_png(shot)
    height, width = len(rows), len(rows[0])
    marked = [row[:] for row in img]
    R.draw_fps(marked, 888)         # the box itself is checked separately
    want = screen_image(marked, cells)

    def box(x, y):                  # where the FPS counter is
        return 296 <= x < 320 and 2 <= y < 12

    best = None
    for oy in range(height - 199):
        for ox in range(width - 319):
            seen, back, bad = {}, {}, 0
            for y in range(200):
                got = rows[oy + y]
                for x in range(320):
                    if box(x, y):
                        continue
                    c, rgb = want[y][x], got[ox + x]
                    if seen.setdefault(c, rgb) != rgb or back.setdefault(rgb, c) != c:
                        bad += 1
                if best is not None and bad >= best[0]:
                    break
            else:
                best = (bad, ox, oy, seen)
            if best is not None and best[0] == 0:
                break
        if best is not None and best[0] == 0:
            break
    bad, ox, oy, seen = best
    black, white = rows[oy][ox], seen.get(1)
    shown = None
    for value in range(1000):
        probe = R.blank()
        R.draw_fps(probe, value)
        lit = [[probe[y // 2][x // 2] != 0 for x in range(296, 320)] for y in range(2, 12)]
        got = [rows[oy + y][ox + 296:ox + 320] for y in range(2, 12)]
        if all((p != black) == l and (not l or white in (None, p))
               for gl, ll in zip(got, lit) for p, l in zip(gl, ll)):
            shown = value
            break
    return (bad, ox, oy), width, height, len(seen), shown, match_palette(seen)


def main():
    args = sys.argv[1:]
    precalc = 1 if "--precalc" in args else 0
    frames = [int(a) for a in args if a.isdigit()] or [0, 1, 10]
    tag = "precalc" if precalc else "cube"
    model = ["-ntsc"] if "--ntsc" in args else ["-pal"]
    ship = "--ship" in args
    nosync = 1 if "--nosync" in args else 0
    nobj = next((int(a.split("=")[1]) for a in args if a.startswith("--nobj=")), 3)
    viewer = "--viewer" in args
    model_no = next((int(a.split("=")[1]) for a in args if a.startswith("--model=")), 0)
    if ship:
        tag = "ship" if nobj == 3 else "ship%d" % nobj
        import scene as S
    count = next((int(a.split("=")[1]) for a in args if a.startswith("--count=")), 1)
    if viewer:
        tag = "viewer%d" % model_no if count == 1 else "viewer%dx%d" % (model_no, count)
        import models as M
    failed = False
    for n in frames:
        if viewer:
            prg, _ = run_test.build("%s_stop%d" % (tag, n), "ship.asm", VIEWER=1, MODEL=model_no,
                                    STARTN=count, STOPAT=n, FREERUN=nosync)
        elif ship:
            prg, _ = run_test.build("%s_stop%d" % (tag, n), "ship.asm", STOPAT=n, FREERUN=nosync, NOBJ=nobj)
        else:
            prg, _ = run_test.build("%s_stop%d" % (tag, n), PRECALC=precalc, STOPAT=n, FREERUN=nosync)
        shot = os.path.join(HERE, "%s_frame%d%s%s.png" % (tag, n, "_ntsc" if "--ntsc" in args else "", "_nosync" if nosync else ""))
        if os.path.exists(shot):
            os.remove(shot)
        subprocess.run([X64SC, "-default", "-console"] + model + [ "-warp", "+sound", "-VICIIfilter", "0", "-VICIIextpal", "-VICIIpalette", "colodore",
                        # neutral colour controls: the screenshot then holds the palette file's RGB
                        "-VICIIsaturation", "1000", "-VICIIbrightness", "1000", "-VICIIcontrast", "1000",
                        "-VICIItint", "1000", "-VICIIgamma", "1000",
                        "-autostartprgmode", "1", "-limitcycles", str(6000000 + (400000 * nobj if ship else 400000 * count if viewer else 250000) * n),
                        "-exitscreenshot", shot, "-autostart", prg],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=300)
        assert os.path.exists(shot), "VICE wrote no screenshot"
        angles = R.frame_angles(n % run_test.gen_data.NFRAMES if precalc else n)
        if viewer:
            img, _, cells = M.view(model_no, n, count)
        elif ship:
            img, _, cells = S.frame(nobj, n)
        else:
            img = R.draw_scene(*R.geometry(*angles))
            cells = {i: 0xBF for i in range(1000)}
        (bad, ox, oy), w, h, colors, shown, palette = compare(shot, img, cells)
        buf = "A ($6000)" if n % 2 == 0 else "B ($E000)"
        print("frame %d, buffer %s: %dx%d screenshot, display at (%d,%d), %d wrong pixels, "
              "fps counter shows %s, %d colours as in palette %s" % (n, buf, w, h, ox, oy, bad, shown, colors, palette))
        failed = failed or bad != 0 or shown is None or palette is None
    if failed:
        sys.exit("VICE output differs from the reference")
    print("OK")


if __name__ == "__main__":
    main()
