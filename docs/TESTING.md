# Testing the game

How `mega/land.asm` is checked, and what has been measured. Back to the [main README](../README.md).

## The reference tests

`mega/ref_land.py` is the specification. `mega/test_land.py` runs the assembled program in the
py65 6502 emulator and compares it with the reference: every byte of the picture, every pixel of the text
around it (worked out from the screen, the colour RAM and the characters), the state of the game and the SID registers.

```
python mega/test_land.py --quick     # a few minutes
python mega/test_land.py             # everything, much longer
python mega/test_land.py --ntsc      # ... with the machine in NTSC (lines of 65 cycles, 263 of them)
python mega/test_start.py            # the start screen, on a model of raster, timer, turbo, REU
```

Needed: Python 3, `pip install py65`, and 64tass as `tools/64tass/64tass.exe`. The test assembles
the sources again for each part, so do not edit them while it runs.

It checks:

0. the controls: every state of the joystick, its button and the E key;
1. single pictures: random places, heights, headings and tilts, with shots in the air;
2. flights with a scripted joystick (take off, landing, crash, random, a long tour), with the
   cycles of the two rendering phases;
3. the game: all nine pads, the score, three crashes and a new game, every tune;
4. the whole program with a fake raster: every picture shown is complete, the display never
   falls into clearing and filling, and no line of the picture can become a bad line.

## Measured

The version with the guns: a picture of 132 rows, the bar and the fuel gauge as the VIC's text
around it.
**py65** figures are CPU cycles without the time of the REU transfers.

| what | value | how |
|---|---|---|
| gap between two displays | about 683 000 cycles | py65 |
| phase 1 (world, edges, span lists), largest | 641 715 | py65, densest object views, guns firing |
| phase 2 (clear and fill), largest | 423 524 | py65, a random flight of the full test |
| most spans in a row | 31 of 32 | py65 |
| pictures a second | 24.9 to 25.1, none late (guns firing, climbing, about 12 s) | Ultimate 64-II, firmware 3.15a, PAL, 64 MHz |

The densest object views and tall objects right in front of the camera were also compared with the
reference pixel for pixel (one-off scripts, not in the repository).

On the real machine the pictures of this version were not compared with the reference, and the
buttons were pressed by writing into its memory. Not tried: 48 MHz boards, other firmware.

With the start screen and NTSC (real Ultimate 64-II, measured): PAL and NTSC are recognised; NTSC
runs 29.9 pictures a second at 59.8 video frames. The turbo is not there for the first 2.5 s after a
program starts (the CPU runs at 1 MHz), which the start screen waits out. Switching the machine from
NTSC back to PAL over the network left its clock at NTSC's rate (52 frames a second).

## On the Ultimate

```
python mega/run.py land           # build, upload, run, measure pictures a second
python mega/run.py land go        # ... and past the start screen (else it waits for SPACE)
python mega/run.py joy up e fire  # hold directions, the engine (fire), the guns (E); "joy" alone lets go
```

The machine's address is `IP` in `mega/run.py`. The network password comes from
`ULTIMATE_PASSWORD` in the environment or in a `.env` file (never commit it) and is not printed.
