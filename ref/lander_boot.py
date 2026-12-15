"""The start screen of the flying build (BOOT=1): a text screen like a BIOS that says what
machine this is and whether the turbo works. boot.asm must match this byte for byte (the
text and the decisions; the timing itself can only be measured on the machine).

The speed is not read from a register, it is measured: a loop of known length runs
between the start and the stop of CIA 2 timer A, which counts the real 985 kHz (PAL) or
1.023 MHz (NTSC) clock whatever the CPU does. clock = LOOP_CYCLES / ticks * that clock.
Two measurements: with the turbo off, and with the turbo set to the value the game uses.

    machine                                  how it is told
    Ultimate 64-II class, turbo max 64       turbo registers answer, clock >= 56 MHz
    Ultimate 64 class, turbo max 48          turbo registers answer, clock >= 40 MHz
    Ultimate, turbo below 40 MHz             registers answer and it is faster, but slow
    Ultimate, turbo not active               registers answer ($d031 reads back) but no speedup
    fast CPU, fixed speed                    no registers, but already faster than 1.5 MHz
    stock C64 or an emulator                 no registers, 1 MHz: they cannot be told apart
"""

NLOOP = 39
LOOP_CYCLES = NLOOP * 1284 - 1 + 5          # dex/bne x 256 nested, and the timer stop
CLOCK_PAL, CLOCK_NTSC = 0.985248, 1.022727  # MHz of the real clock of the CIA timer
K = (round(LOOP_CYCLES * 10 * CLOCK_NTSC), round(LOOP_CYCLES * 10 * CLOCK_PAL))   # [pal]
FAST, FAST64 = 400, 560                     # MHz * 10: "turbo 48 class", "turbo 64 class"
COLS = 40

M_STOCK, M_FIXED, M_NOTACTIVE, M_LOW, M_U64, M_U64II = range(6)
T_NONE, T_FIXED, T_NOTACTIVE, T_OK = range(4)


def mhz10(ticks, pal):
    """MHz * 10, rounded, as the 6502 divides it: (K + ticks / 2) / ticks."""
    return min((K[pal] + (ticks >> 1)) // ticks, 999)


def screen_code(ch):
    if "a" <= ch <= "z":
        return ord(ch) - 96
    return ord(ch)                          # digits, space and punctuation are the same


def encode(text):
    return [screen_code(c) for c in text]


def decide(pal, tb, tt, rb):
    """Inputs: video standard, ticks without and with the turbo, and what $d031 read back
    after the turbo value was written ($ff when nothing answers). Returns the fields."""
    mb, mt = mhz10(tb, pal), mhz10(tt, pal)
    regs = rb != 0xFF
    working = mt >= mb * 2
    if regs and working:
        machine = M_U64II if mt >= FAST64 else M_U64 if mt >= FAST else M_LOW
        turbo = T_OK
    elif regs:
        machine, turbo = M_NOTACTIVE, T_NOTACTIVE
    elif mb >= 15:
        machine, turbo = M_FIXED, T_FIXED
    else:
        machine, turbo = M_STOCK, T_NONE
    warn = mt < FAST
    hint = machine in (M_NOTACTIVE, M_STOCK)
    return dict(mb=mb, mt=mt, regs=regs, machine=machine, turbo=turbo, warn=warn, hint=hint)


VALUE_COL = 20


def dotted(name):
    """A label padded with dots to 19 characters and a space: the value starts at column 20."""
    return (name + " ").ljust(VALUE_COL - 1, ".") + " "


HEADER = "hover lander - system check"
LABELS = [(3, "video standard"), (4, "cpu clock (start)"), (5, "turbo registers"),
          (6, "cpu clock (turbo)")]
MACHINE_ROW, TURBO_ROW, INDENT = 8, 11, 2      # their values are on the row below, indented
MACHINE = ["stock c64 or emulator", "fast cpu, speed fixed", "ultimate, turbo not active",
           "ultimate, turbo below 40 mhz", "ultimate 64 (turbo max 48)", "ultimate 64-ii (turbo max 64)"]
TURBO = ["not available", "fixed by the machine", "no speedup", "on and working"]
VIDEO = ["ntsc 60 hz", "pal 50 hz"]
REGS = ["not found", "found"]
HINT = "on an ultimate: set turbo control to"
HINT2 = "u64 turbo registers in the menu"
WARN = "warning: under 48 mhz, expect low fps"
START = "press fire or space to start"
NOTE = "speeds are measured with a cia timer"
HINT_ROW, WARN_ROW, START_ROW, NOTE_ROW = 14, 17, 20, 23


def put(screen, row, col, text):
    for i, c in enumerate(encode(text)):
        screen[row * COLS + col + i] = c


def number(mhz):
    """'63.9 mhz' with the leading zeros of the integer part left out."""
    v = mhz
    return "%d.%d mhz" % (v // 10, v % 10)


def screen(pal, tb, tt, rb):
    """The 1000 screen codes of the finished report."""
    d = decide(pal, tb, tt, rb)
    s = [32] * 1000
    put(s, 0, 0, HEADER)
    put(s, 1, 0, "=" * 40)
    for row, name in LABELS:
        put(s, row, 0, dotted(name))
    put(s, 3, VALUE_COL, VIDEO[pal])
    put(s, 4, VALUE_COL, number(d["mb"]))
    put(s, 5, VALUE_COL, REGS[d["regs"]])
    put(s, 6, VALUE_COL, number(d["mt"]))
    put(s, MACHINE_ROW, 0, "machine")
    put(s, MACHINE_ROW + 1, INDENT, MACHINE[d["machine"]])
    put(s, TURBO_ROW, 0, "turbo")
    put(s, TURBO_ROW + 1, INDENT, TURBO[d["turbo"]])
    if d["hint"]:
        put(s, HINT_ROW, 0, HINT)
        put(s, HINT_ROW + 1, 0, HINT2)
    if d["warn"]:
        put(s, WARN_ROW, 0, WARN)
    put(s, START_ROW, 0, START)
    put(s, NOTE_ROW, 0, NOTE)
    return bytes(s), d


assert all(len(t) <= COLS for t in (HEADER, HINT, HINT2, WARN, START, NOTE))
assert all(INDENT + len(t) <= COLS for t in MACHINE + TURBO)
assert all(VALUE_COL + len(t) <= COLS for t in VIDEO + REGS)
