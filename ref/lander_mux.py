"""Sprite multiplexer: more sprites on the screen than the VIC-II has.

The craft and its exhaust need a 2 x 2 block of sprites each (24 x 42 sprite pixels); a hardware
sprite can show another picture lower on the screen once it has finished its 21 lines. So the
craft's top and bottom halves share two hardware sprites (0 and 1), the exhaust's halves two more
(2 and 3), and sprites 4 to 7 form a pool for bullets and enemies that is handed out in order of
the screen line.

A frame's sprites are a list of entries (x, y, pointer, colour, hw): hw = 0..7 pins the entry to
that hardware sprite, None takes the next one of the pool 4..7 (round robin in the order of y).
schedule() turns the list into

  prime   what the registers hold from the start of the frame: per hardware sprite its first entry
  events  later entries: at raster line `line` (the line where the previous user of the sprite is
          done, y + 21) the hardware sprite gets its next entry; sorted by line, ties in the
          order the entries were sorted (y, then the order they were added)

and the entries that cannot be shown (the hardware sprite is still busy at their y, y above MAXY,
more than MAXEV events) are dropped. The 6502 (mux.asm) makes exactly the same tables.

Timing, from the VIC-II sprite rules (checked in VICE, see vice/run_lander_vice.py): a sprite with
Y register y fetches its data in the lines y .. y + 20 and shows them in the lines y + 1 .. y + 21.
Writing the next Y and pointer at the start of line y + 21 (a raster interrupt there) starts the
next picture in the very next line, so two pictures can be stacked without a gap.
"""

HEIGHT = 21             # lines of a sprite
POOL = (4, 5, 6, 7)
MAXY = 250              # entries lower than this are dropped (the frame interrupt is at line 251)
MAXEV = 16
MAXENTRIES = 16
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
    free = [0] * 8              # line from which a hardware sprite can start its next picture
    prime = {}
    events = []
    shown = []
    rr = 0
    for i in order:
        e = entries[i]
        if e.y > MAXY:
            break
        hw = POOL[rr] if e.hw is None else e.hw
        if free[hw] > e.y:
            continue
        if hw in prime and len(events) == MAXEV:
            continue
        if e.hw is None:
            rr = (rr + 1) & 3
        if hw in prime:
            events.append((free[hw], hw, e.x, e.y, e.ptr, e.col))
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
