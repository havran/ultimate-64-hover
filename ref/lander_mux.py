"""Sprite multiplexer: more sprites on the screen than the VIC-II has.

The craft and its exhaust each need a 2 x 2 block of sprites (24 x 42 sprite pixels), which is all
eight hardware sprites. But a hardware sprite is only busy for 21 lines: above the craft, or below
its exhaust, or beside its top, it is free for something else (bullets, enemies) and is pointed at
the craft's picture later.

A frame's sprites are a list of entries (x, y, pointer, colour, hw): hw = 0..7 pins the entry to that
hardware sprite (the craft and the exhaust), None lets the multiplexer choose a hardware sprite that
is free (highest number first: a lower number is in front on the screen). schedule() turns the list
into

  prime   what the registers hold from the start of the frame: per hardware sprite its first entry
  events  later entries: at raster line `line` (the line after the previous picture of the
          sprite ended, y + 22) the hardware sprite gets its next entry; sorted by line, ties in
          the order the entries were sorted (y, then the order they were added)

Entries that cannot be shown are dropped: no hardware sprite is free at their y (a sprite needs
GAP lines between two pictures, and must be done before a pinned picture that comes later),
y above MAXY, more than MAXEV events. The 6502 (mux.asm) makes exactly the same tables.

Timing, from the VIC-II sprite rules (checked in VICE, see vice/run_lander_vice.py): a sprite with
Y register y fetches its data in the lines y .. y + 20 and shows them in the lines y + 1 .. y + 21.
The next picture's X, Y, pointer and colour are written in the line y + 22 (a raster interrupt),
so the interrupt may be GAP - 1 lines late before the next picture is missed.
"""

HEIGHT = 21             # lines of a sprite
GAP = 3                 # lines between two pictures of one hardware sprite
MAXY = 250              # entries lower than this are dropped (the frame interrupt is at line 251)
MAXEV = 16
MAXENTRIES = 32
FRAME_LINE = 251


class Entry:
    def __init__(self, x, y, ptr, col, hw=None):
        self.x, self.y, self.ptr, self.col, self.hw = x, y, ptr, col, hw

    def __repr__(self):
        return "Entry(%r, %r, %r, %r, %r)" % (self.x, self.y, self.ptr, self.col, self.hw)


def schedule(entries):
    """(prime, events, shown): prime[hw] = (x, y, ptr, col), events = [(line, hw, x, y, ptr, col)],
    shown = [(entry, hw)] in the order they were accepted."""
    assert len(entries) <= MAXENTRIES
    order = sorted(range(len(entries)), key=lambda i: entries[i].y)      # stable
    pin = [255] * 8             # y of the next pinned picture of a hardware sprite that is not placed yet
    pin2 = [255] * 8            # and of the one after it (at most two, GAP lines apart)
    for e in entries:
        if e.hw is not None and e.y <= MAXY:
            assert pin2[e.hw] == 255, "at most two pinned pictures on a hardware sprite"
            if e.y < pin[e.hw]:
                pin[e.hw], pin2[e.hw] = e.y, pin[e.hw]
            else:
                pin2[e.hw] = e.y
    for hw in range(8):
        assert pin2[hw] == 255 or pin2[hw] >= pin[hw] + HEIGHT + GAP, "pinned pictures overlap"
    free = [0] * 8              # the line a hardware sprite's last picture ends (its y + 21)
    prime = {}
    events = []
    shown = []
    for i in order:
        e = entries[i]
        if e.y > MAXY:
            break
        if e.hw is not None:
            hw = e.hw
            pin[hw], pin2[hw] = pin2[hw], 255
        else:
            for hw in range(7, -1, -1):
                if free[hw] + GAP <= e.y and (pin[hw] == 255 or e.y + HEIGHT + GAP <= pin[hw]):
                    break
            else:
                continue
        if hw in prime and len(events) == MAXEV:
            continue
        if hw in prime:
            events.append((free[hw] + 1, hw, e.x, e.y, e.ptr, e.col))
        else:
            prime[hw] = (e.x, e.y, e.ptr, e.col)
        free[hw] = min(e.y + HEIGHT, 255)
        shown.append((e, hw))
    events.sort(key=lambda ev: ev[0])                                   # stable
    return prime, events, shown


def registers(prime):
    """($d015, $d010) for the prime: the sprites in use, and the ninth bit of their x."""
    enable = msb = 0
    for hw, (x, _, _, _) in prime.items():
        enable |= 1 << hw
        if x >= 256:
            msb |= 1 << hw
    return enable, msb


# ---------------------------------------------------------------- shapes of the pool sprites
# Sprite blocks 24 .. 28 of both VIC banks ($0600 + 64 * k in the bank), multicolour: 21 rows of 12
# cells, a cell is 0 (transparent), 1 ($d025), 2 (the sprite's own colour) or 3 ($d026).
PTR0 = 24
NSHAPES = 9                     # 0 .. 4 test shapes, 5 .. 8 the shot (one block for each of 4 shots)


def _shapes():
    rows = lambda f: [[f(r, c) for c in range(12)] for r in range(HEIGHT)]
    box = rows(lambda r, c: 0 if r > 7 else 1 if r in (0, 7) or c in (0, 11) else 2)
    bar = rows(lambda r, c: 3 if 4 <= c <= 7 else 0)
    dot = rows(lambda r, c: 2 if r < 5 and 5 <= c <= 6 else 0)
    stripes = rows(lambda r, c: 1 + (r + c) % 3)
    empty = rows(lambda r, c: 0)
    shot = rows(lambda r, c: 0 if r > 5 else (1 if r in (0, 5) and c in (5, 6) or 1 <= r <= 4 and c in (4, 7)
                                              else 2 if 1 <= r <= 4 and c in (5, 6) else 0))
    return [box, bar, dot, stripes, empty, shot, shot, shot, shot]


SHAPES = _shapes()


def shape(ptr):
    return SHAPES[ptr - PTR0]


def shape_bytes(k):
    """The 64 bytes of shape k in the VIC bank (3 bytes a row, 4 cells a byte, the first in bits 7, 6)."""
    out = bytearray(64)
    for r, row in enumerate(SHAPES[k]):
        for c, v in enumerate(row):
            out[3 * r + c // 4] |= v << (6 - 2 * (c % 4))
    return bytes(out)


PLUME_DY = 14
# hardware sprite of piece k: craft 0..3, exhaust 4..7 (top left, top right, bottom left, bottom right)
CRAFT_HW = (1, 4, 0, 3, 2, 5, 1, 4)
CRAFT_X = 160           # sprite x of the craft's left sprites (lander_ship.SPRITE_X)


def craft_entries(spry, x=CRAFT_X, col=15, plume_col=7):
    """What craft_show adds, in its order: the craft (blocks 16 .. 19) and the exhaust (20 .. 23),
    in two halves each, on hardware sprites chosen so that the craft is in front of the exhaust and
    two sprites stay free for the pool the whole time:
        left   craft bottom 0, craft top 1 (then the bottom of the exhaust again), exhaust top 2
        right  craft bottom 3, craft top 4 (the same), exhaust top 5
    The bottom of the exhaust starts 14 lines after the craft's top ended, so the sprite is free."""
    out = []
    for k in range(7, -1, -1):
        dx = 24 * (k & 1)
        dy = 21 * ((k >> 1) & 1) + (PLUME_DY if k >= 4 else 0)
        out.append(Entry(x + dx, spry + dy, 16 + k, col if k < 4 else plume_col, CRAFT_HW[k]))
    return out


# A scene for the pool (VICE and the Ultimate, MUXTEST=1): x, y, shape (block 24 + k), colour.
TEST_SCENE = [
    (40, 60, 0, 2), (64, 60, 1, 5), (88, 60, 2, 6), (112, 60, 3, 7),         # a row of four
    (40, 70, 1, 8), (64, 75, 0, 9),                                          # overlapping the row
    (40, 100, 3, 10), (250, 100, 0, 3), (300, 110, 1, 4),                    # x above 255
    (250, 135, 3, 13), (300, 150, 0, 14), (330, 140, 2, 15),                 # beside the craft
    (40, 200, 0, 11), (88, 200, 1, 12), (136, 205, 2, 1),                    # low on the screen
    (150, 120, 3, 9), (184, 132, 0, 12), (200, 162, 2, 13),                  # over and under the craft's pictures
]


def test_entries():
    return [Entry(x, y, PTR0 + k, col) for x, y, k, col in TEST_SCENE]


def paint(out, sprites):
    """Draw sprites into out[line][x] of the 320 x 200 screen, the lowest hardware number in front.
    A sprite is (hw, x, y, rows, colours): 21 rows of 12 cells, value v is colours[v]."""
    for hw, x, y, rows, colours in sorted(sprites, key=lambda s: -s[0]):
        for r, row in enumerate(rows):
            for c, v in enumerate(row):
                sx, sy = x - 24 + 2 * c, y - 50 + r
                if v and 0 <= sy < 200:
                    for k in range(2):
                        if 0 <= sx + k < 320:
                            out[sy][sx + k] = colours[v]


def draw_pool(out, entries, colour1, colour3):
    """Draw the pool sprites that schedule() shows into out[line][x] of the 320 x 200 screen (value 1
    and 3 are the shared colours colour1 and colour3), back to front."""
    _, _, shown = schedule(entries)
    for e, hw in sorted(shown, key=lambda s: -s[1]):
        if e.hw is not None:
            continue
        for r, row in enumerate(shape(e.ptr)):
            for c, v in enumerate(row):
                sx, sy = e.x - 24 + 2 * c, e.y - 50 + r
                if v and 0 <= sy < 200:
                    for k in range(2):
                        if 0 <= sx + k < 320:
                            out[sy][sx + k] = {1: colour1, 2: e.col, 3: colour3}[v]


def lines(entries, shape):
    """What the VIC shows: {(line, x): value} for sprite pixel value 1..3 (not 0), lowest hardware
    sprite in front. shape(ptr) gives 21 rows of 24 sprite pixels (multicolour: 12 two-pixel
    cells, each 2 screen pixels wide; the value is per cell). Positions as the VIC counts them:
    sprite x 24 is the left edge of the 320 wide screen, y + 1 the first line shown."""
    _, _, shown = schedule(entries)
    out = {}
    for e, hw in sorted(shown, key=lambda s: -s[1]):                     # back to front
        rows = shape(e.ptr)
        for r in range(HEIGHT):
            for c in range(12):
                v = rows[r][c]
                if v:
                    for k in range(2):
                        out[(e.y + 1 + r, e.x + 2 * c + k)] = (v, e.col)
    return out
