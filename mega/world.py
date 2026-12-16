"""The world of the landscape: 128 x 128 corners of heights with several landing pads.

It is too big to keep in the C64's memory beside the picture, so the program keeps it in the REU and
holds only a 16 x 16 window of it (mega/world.asm). The same waves as ref/lander.py's 64 x 64 map,
with longer ones over them for seas and highlands.
"""
import math

N = 128
MASK = N - 1
PADN = 3                    # a pad is PADN x PADN tiles, flat
TOP = 85                    # no corner higher than this (the camera stays above)
PAD_LOW = 14                # a pad stands at least this high above the sea
# the first is the start (ref/lander.py's place); the others are looked for around these
WANT = ((24, 52), (84, 24), (110, 70), (60, 90), (16, 100), (100, 112), (56, 20), (10, 16))


def raw_height(x, z):
    a = 2 * math.pi / N
    return (24 * math.sin(a * (4 * x + 2 * z)) + 18 * math.sin(a * (3 * x - 5 * z) + 1.0)
            + 11 * math.sin(a * (11 * x + 4 * z) + 2.0) + 7 * math.sin(a * (7 * x + 13 * z) + 0.5)
            + 16 * math.sin(a * (x + 2 * z) + 4.0))


def build(start):
    """(heights[z][x], pads as (x, z, height)); start = the first pad's near left tile."""
    hm = [[max(0, min(TOP, int(round(raw_height(x, z) + 24)))) for x in range(N)] for z in range(N)]
    pads = []

    def clear_of_others(x, z):
        return all(min((x - px) & MASK, (px - x) & MASK) > 8 or min((z - pz) & MASK, (pz - z) & MASK) > 8
                   for px, pz, _ in pads)

    for i, (wx, wz) in enumerate((start,) + WANT):
        if i:
            # the nearest place to the wish where the ground is land, well above the sea
            for d in sorted(((dx, dz) for dx in range(-12, 13) for dz in range(-12, 13)),
                            key=lambda d: (d[0] * d[0] + d[1] * d[1], d)):
                x, z = (wx + d[0]) & MASK, (wz + d[1]) & MASK
                if hm[(z + 1) & MASK][(x + 1) & MASK] >= PAD_LOW + 4 and clear_of_others(x, z):
                    wx, wz = x, z
                    break
            else:
                continue
        height = max(PAD_LOW, hm[(wz + 1) & MASK][(wx + 1) & MASK])
        for z in range(PADN + 1):
            for x in range(PADN + 1):
                hm[(wz + z) & MASK][(wx + x) & MASK] = height
        pads.append((wx, wz, height))
    return hm, pads


def is_pad(pads, x, z):
    return any((x - px) & MASK < PADN and (z - pz) & MASK < PADN for px, pz, _ in pads)


if __name__ == "__main__":
    hm, pads = build((31, 42))
    flat = [h for row in hm for h in row]
    print("heights %d .. %d, sea corners %.0f %%" % (min(flat), max(flat), 100.0 * flat.count(0) / len(flat)))
    print("pads:", pads)
