"""The test picture of mega/proto.asm: 160 x 100 pixels, one byte (0 .. 15 = VIC colour) each, written to
mega/pattern.bin (100 rows of 256 bytes, 160 used). It is also the reference of mega/test_proto.py."""
import os

W, H = 160, 100


def pixel(x, y):
    if x in (0, W - 1) or y in (0, H - 1):
        return 1                                    # white frame: the edges must be straight and complete
    if x in (1, W - 2) or y in (1, H - 2):
        return 2                                    # red line inside it
    if x == (y * 3) >> 1:
        return 7                                    # a slanted line: shows shear
    if y < 10:
        return 1 if (x + y) & 1 else 0              # one pixel checkerboard
    if y < 80:
        return (x >> 3) & 15                        # 16 colours in stripes 8 pixels wide
    if y < 90:
        return ((y - 80) * 3 + (x >> 4)) & 15       # a gradient
    return 1 if x & 1 else 6                        # one pixel columns


def picture():
    return [[pixel(x, y) for x in range(W)] for y in range(H)]


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "pattern.bin"), "wb") as f:
        for row in picture():                       # a row every 256 bytes: the reads never cross a page
            f.write(bytes(row) + bytes(256 - W))


if __name__ == "__main__":
    main()
