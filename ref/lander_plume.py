"""Exhaust particles of the flying craft: little dots that fly out of the underside.

They live in the screen space of a second 2 x 2 sprite canvas (sprites 4 to 7, behind
the craft's), 24 x 42 sprite pixels like the craft's, standing PLUME_DY lines lower.
Positions are in half pixels. A particle lives LIFE frames and is white, then yellow,
then dark grey. The random numbers come from an 8 bit LFSR, so the 6502 (plume.asm)
makes exactly the same dots.

Emission (see lander_fly._engine): the hover engine (fire) 2 particles a frame going
down, a sideways push 1 particle going the other way than the craft is pushed.
"""
import lander_ship as SH

NP = 24                         # particles
LIFE = 12                       # frames
DY = SH.PLUME_DY                # the plume canvas is this many lines below the craft's
EX2 = SH.SPRW                   # emission point, half pixels: under the craft's centre
EY2 = 2 * (SH.CVY - DY + 4)
XMAX2, YMAX2 = 2 * SH.SPRW - 1, 2 * SH.SPRH - 1
SEED = 0xA7
JX = (0, 1, -1, 0)              # sideways jitter by the low two bits of the random number
WHITE, YELLOW, DARK = 1, 2, 3   # pixel values: $d025, the sprite's own colour, $d026
INDIVIDUAL_COLOUR = 7
COLOUR_BY_AGE = [0] + [WHITE if a < 4 else YELLOW if a < 8 else DARK for a in range(1, LIFE + 1)]
EMPTY = tuple((0, 0, 0, 0, 0) for _ in range(NP))   # x, y, vx, vy, age (0 = free)
DEAD = (0, 0, 0, 0, 0)

assert XMAX2 == 47 and YMAX2 == 83
assert 0 <= EY2 < YMAX2


def next_rng(r):
    return (r >> 1) ^ (0xB8 if r & 1 else 0)


def step(plume, rng, emit, vyb, exv, burst=False):
    """(particles, rng) after one frame: move and age, then emit into free places. burst: an
    explosion, the particles fly off every way (-3 .. 4 half pixels a frame)."""
    out = []
    for x, y, vx, vy, age in plume:
        if age:
            age += 1
            if age > LIFE:
                out.append(DEAD)
                continue
            x, y = x + vx, y + vy
            if not (0 <= x <= XMAX2 and 0 <= y <= YMAX2):
                out.append(DEAD)
                continue
            out.append((x, y, vx, vy, age))
        else:
            out.append(DEAD)
    for i in range(NP):
        if not emit:
            break
        if not out[i][4]:
            rng = next_rng(rng)
            vx, vy = (exv + JX[rng & 3], vyb + (rng >> 2 & 1)) if not burst else ((rng & 7) - 3, (rng >> 3 & 7) - 3)
            out[i] = (EX2, EY2, vx, vy, 1)
            emit -= 1
    return tuple(out), rng


def canvas(plume, below=None, cover=None):
    """SPRH rows of SPRW values 0 .. 3, later particles over earlier ones. With cover (see
    lander_ship.render_world) the pixels hidden by something nearer than the craft are 0."""
    rows = [[0] * SH.SPRW for _ in range(SH.SPRH)]
    for x, y, _, _, age in plume:
        if age:
            rows[y >> 1][x >> 1] = COLOUR_BY_AGE[age]
    return SH.cut(rows, cover, below, DY) if cover is not None else rows


def sprite_y(below):
    return SH.sprite_y(below) + DY


def colours():
    return {WHITE: SH.SPRITE_COLOURS[SH.WHITE], YELLOW: INDIVIDUAL_COLOUR, DARK: SH.SPRITE_COLOURS[SH.DARK_GREY]}
