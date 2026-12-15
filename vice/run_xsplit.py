"""Run vice/xsplit.asm in VICE (1 MHz, cycle exact) and list, for each line of the sprite, where
its pixels are: does one hardware sprite show twice in a line when X is rewritten in the middle?
(An image is 13 pixels in a line, so a line with 26 is two images; a "first/second" split with 13 in
all is one image cut by the X change: it keeps shifting out where it was.)

    python vice/run_xsplit.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import run_lander_vice as V  # noqa: E402

ROOT = V.ROOT
BUILD = os.path.join(ROOT, "build")


def main(n):
    os.makedirs(BUILD, exist_ok=True)
    V.stub_roms()
    prg = os.path.join(BUILD, "xsplit.prg")
    subprocess.run([V.LT.ASM, "-a", "-q", os.path.join("vice", "xsplit.asm"), "-D", "N=%d" % n, "-o", prg], cwd=ROOT, check=True)
    mon = os.path.join(BUILD, "xsplit.mon")
    shot = os.path.join(HERE, "xsplit.png")
    if os.path.exists(shot):
        os.remove(shot)
    with open(mon, "w") as f:
        f.write('load "%s" 0 0801\ng 080d\n' % prg.replace(os.sep, "/"))
    run = subprocess.run(V.vice_command() + [
        "-pal", "-kernal", os.path.join(V.STUB, "kernal.rom"), "-basic", os.path.join(V.STUB, "basic.rom"),
        "-chargen", os.path.join(V.STUB, "chargen.rom"), "-drive8type", "0", "+sound", "-warp",
        "-VICIIfilter", "0", "-moncommands", mon, "-limitcycles", "3000000", "-exitscreenshot", shot],
        capture_output=True, text=True, timeout=300)
    assert os.path.exists(shot), "no screenshot: " + (run.stdout + run.stderr)[-800:]
    rows = V.read_png(shot)
    bg = rows[0][0]
    lines = []
    for y, row in enumerate(rows):
        xs = [x for x, p in enumerate(row) if p != bg]
        if xs:
            lines.append((y, xs))
    print("screenshot %dx%d, %d lines with sprite pixels; one image is 13 pixels in a line" % (len(rows[0]), len(rows), len(lines)))
    twice = sum(len(xs) >= 26 for _, xs in lines)
    print("lines with two complete images: %d" % twice)
    first = lines[0][1][0] if lines else 0
    for n, (y, xs) in enumerate(lines):
        segs, start = [], xs[0]
        for a, b in zip(xs, xs[1:] + [None]):
            if b != a + 1:
                segs.append((start, a))
                start = b
        x1 = 24 + 9 * n + 8                # screen x of the first image (hw x - 24 + 32)
        one = [s for s in segs if s[0] < x1 + 24]
        two = [s for s in segs if s[0] >= x1 + 24]
        print("row %2d (line %3d, x1 %3d, x2 %3d): first %s, second %s%s" % (
            n, y, 24 + 9 * n, 72 + 9 * n, one, two, "   <== TWO IMAGES" if len(xs) >= 26 else ""))


if __name__ == "__main__":
    for n in (2, 4, 6):
        print("--- delay N = %d (%d cycles)" % (n, 5 * n))
        main(n)
