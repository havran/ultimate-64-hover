"""The world of the landscape: 512 x 512 tiles, a sea with one big island and six small ones.

The program keeps only a coarse map of 128 x 128 points (one every 4 tiles) and makes the corners
it needs from it as it flies (mega/world.asm): bilinear interpolation, a little noise on the land so
that the ground is not smooth, and the flat landing pads laid over that. The coarse map also is the
radar's map, a pixel for 4 x 4 tiles.
"""
import math
import random

N = 512
MASK = N - 1
C = 128                     # coarse points a side
K = N // C                  # tiles between two of them
PADN = 3                    # a pad is PADN x PADN tiles, flat
TOP = 112                   # no corner higher than this (the camera stays above 140)
PAD_LOW = 14                # a pad stands at least this high above the sea
# the height each pad is looked for at: three on the big island (the first is the start)
PAD_AIMS = (24, 72, 44, 56, 64, 30, 40, 18, 20)
PAD_APART = 50              # tiles between two pads at least

# islands: centre (coarse), radius (coarse), peak height
ISLANDS = [(50, 58, 30, 112), (100, 28, 12, 90), (108, 92, 14, 104), (68, 108, 9, 72),
           (16, 18, 8, 66), (20, 104, 7, 56), (90, 62, 5, 40)]
SHORE, JITTER = 4, 3        # the lowest hills stand on this; every point of land is this much uneven


def _wobble(rnd):
    """A random closed curve: radius factor by angle."""
    waves = [(k, rnd.uniform(0.04, 0.22) / k ** 0.5, rnd.uniform(0, 7)) for k in (2, 3, 5, 8)]
    return lambda a: 1 + sum(s * math.sin(k * a + p) for k, s, p in waves)


def _coarse(rnd):
    """Many narrow hills with valleys between them; the higher they are the fewer."""
    out = [[0] * C for _ in range(C)]
    for cx, cz, r, peak in ISLANDS:
        edge = _wobble(rnd)
        hills = []
        for n in range(max(4, r * r // 18)):
            a, far = rnd.uniform(0, 7), math.sqrt(rnd.random()) * .8 * r
            hills.append((cx + far * math.cos(a), cz + far * math.sin(a), rnd.uniform(1.8, 3.2),
                          1.0 if n == 0 else rnd.uniform(.4, 1.0)))
        for z in range(C):
            for x in range(C):
                d = math.hypot(x - cx, z - cz) / (r * edge(math.atan2(z - cz, x - cx)))
                if d >= 1:
                    continue
                high = max(w * math.exp(-((x - hx) ** 2 + (z - hz) ** 2) / s ** 2) for hx, hz, s, w in hills)
                h = (SHORE + (peak - SHORE) * high + rnd.uniform(-JITTER, JITTER)) * min(1.0, (1 - d) * 3)
                out[z][x] = max(out[z][x], max(0, min(TOP, int(h))))
    return out


_rnd = random.Random(64)
COARSE = _coarse(_rnd)
NOISE = list(range(256))
random.Random(7).shuffle(NOISE)


def smooth(x, z):
    """The coarse map between its points, rounded down."""
    i, j, fx, fz = x // K % C, z // K % C, x % K, z % K
    a, b = COARSE[j][i], COARSE[j][(i + 1) % C]
    c, d = COARSE[(j + 1) % C][i], COARSE[(j + 1) % C][(i + 1) % C]
    return ((a * (K - fx) + b * fx) * (K - fz) + (c * (K - fx) + d * fx) * fz) // (K * K)


def rough(x, z):
    """The ground without the pads: noise of -2 .. 1 on whatever is above the sea."""
    h = smooth(x, z)
    if h:
        h = max(0, min(TOP, h + (NOISE[(NOISE[z & 255] + x) & 255] & 3) - 2))
    return h


def _pads(rnd):
    """(x, z, height) of the pads' near left corners: three on the big island, one on each other."""
    pads = []
    for n, (cx, cz, r, _) in enumerate(ISLANDS):
        for _ in range(3 if n == 0 else 1):
            best = None
            for _ in range(400):
                x = int((cx + rnd.uniform(-.6, .6) * r) * K)
                z = int((cz + rnd.uniform(-.6, .6) * r) * K)
                around = [smooth(x + dx, z + dz) for dz in (-2, 1, 4) for dx in (-2, 1, 4)]
                if min(around) > 4 and all(math.hypot(x - px, z - pz) > PAD_APART for px, pz, _ in pads):
                    score = 2 * (max(around) - min(around)) + abs(smooth(x + 1, z + 1) - PAD_AIMS[len(pads)])
                    if best is None or score < best[0]:
                        best = (score, x, z)
            if best:
                _, x, z = best
                pads.append((x, z, max(PAD_LOW, smooth(x + 1, z + 1))))
    return pads




def _tour(pads):
    """The pads numbered as a round trip would take them: from the first always on to the nearest
    one left. Pad i carries the number i + 1."""
    out, rest = [pads[0]], pads[1:]
    while rest:
        x, z, _ = out[-1]
        near = min(rest, key=lambda p: max(abs((p[0] - x + N // 2) % N - N // 2), abs((p[1] - z + N // 2) % N - N // 2)))
        rest.remove(near)
        out.append(near)
    return out


PADS = _tour(_pads(_rnd))


def pad_cell(pad):
    """The coarse cell a pad is shown in on the radar."""
    return (pad[0] + 1) // K % C, (pad[1] + 1) // K % C


def is_pad(x, z):
    return any((x - px) & MASK < PADN and (z - pz) & MASK < PADN for px, pz, _ in PADS)


def height(x, z):
    for px, pz, h in PADS:
        if (x - px) & MASK <= PADN and (z - pz) & MASK <= PADN:
            return h
    return rough(x, z)


def lazy(make):
    """grid[z][x] = make(x, z), made when first asked for: a million corners need not all exist."""
    class Row(dict):
        def __init__(self, z):
            super().__init__()
            self.z = z

        def __missing__(self, x):
            assert 0 <= x < N
            value = self[x] = make(x, self.z)
            return value

    class Grid(dict):
        def __missing__(self, z):
            assert 0 <= z < N
            value = self[z] = Row(z)
            return value

    return Grid()


HEIGHTS = lazy(height)


if __name__ == "__main__":
    grid = [[height(x, z) for x in range(N)] for z in range(N)]
    print("highest corner %d, steepest step along x %d (the renderer's limit is 31)"
          % (max(map(max, grid)), max(abs(row[x] - row[x - 1]) for row in grid for x in range(N))))
    print("land %.0f %% of the coarse points" % (100 * sum(1 for row in COARSE for h in row if h) / C / C))
    print("pads:", PADS)
