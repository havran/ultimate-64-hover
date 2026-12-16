"""The test picture of mega/hires.asm: 320 x 152 hires pixels, a VIC colour each, written to
mega/hires.bin (152 rows of 256 bytes, 160 used, the left pixel of a pair in the low nibble)."""
import os

W, H = 320, 152


def pixel(x, y):
    if x in (0, W - 1) or y in (0, H - 1):
        return 1                                    # white frame, one pixel
    if x in (1, W - 2) or y in (1, H - 2):
        return 2                                    # red one inside it
    r = (x - 250) ** 2 + (y - 50) ** 2
    if r < 36 * 36:
        return (1, 0, 7, 0, 3, 0)[int(r ** 0.5) // 2 % 6]      # thin rings
    if x == y * 2:
        return 7                                    # a slanted line
    if y < 20:
        return (x + y) & 1                          # checkerboard of single pixels
    if y < 40:
        return 1 if x & 1 else 6                    # one pixel columns
    if y < 56:
        return 1 if x & 2 else 0                    # two pixel columns
    if y < 100:
        return (x >> 3) & 15                        # 16 colours, 8 pixels each
    if y < 124:
        return x & 15                               # every pixel another colour
    return (1, 15, 12, 11, 0, 6, 14, 3)[(x + (y - 124) * 3) >> 2 & 7]


def picture():
    return [[pixel(x, y) for x in range(W)] for y in range(H)]


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, "hires.bin"), "wb") as f:
        for row in picture():
            f.write(bytes(row[x] | row[x + 1] << 4 for x in range(0, W, 2)) + bytes(96))


if __name__ == "__main__":
    main()
