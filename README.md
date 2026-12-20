# c64hover

A landing game over a filled 3D landscape, in 16 colours, for the Commodore 64 Ultimate. Fly over
a world of 512 x 512 tiles with hills, sea, trees, houses, towers and rocks, and land on all nine
pads.

It is inspired by David Braben's **Lander** (1987, Acorn Archimedes) and the games that grew
out of it, **Zarch** (Archimedes) and **Virus** (Atari ST, Amiga and others). It is not a port
of any of them and is not affiliated with their authors or publishers: the code, graphics,
sounds and world are this project's own.

**Download:** `c64hover.prg` from the
[releases](https://github.com/havran/ultimate-64-hover/releases) (test versions).

## Running it

You need:

- A C64 Ultimate or Ultimate 64 Elite II with **64 MHz turbo**, in **PAL** or **NTSC** mode.
  It will not run on a stock C64 or in an emulator, and not on a 48 MHz board.
- **Turbo Control** set to `U64 Turbo Registers` (the game then sets the speed itself).
- **RAM Expansion Unit** enabled.
- A joystick in **port 2**.

Copy the file to the Ultimate (USB or FTP) and choose **Run**. A start screen lists what it
found (PAL or NTSC, the model, turbo, REU), one line a second, says what to switch on if
something is missing, and waits for **SPACE** or the joystick's **fire** (play) or **F1** (the demo, below; it starts by itself after 10 seconds without a key). The turbo shows a
few seconds after the program starts; the screen waits for it.

PAL: 25 pictures a second. NTSC: 30, with the game at the same speed (there a video frame gets
five sixths of a tick of the world).

Tested on one Ultimate 64-II only (firmware 3.15a, 64 MHz, PAL and NTSC).

## Controls

| input | what it does |
|---|---|
| joystick in port 2, directions, or keys **W A S D** | turns the craft that way and tilts it; a tilted craft drifts |
| joystick **fire** or the **=** key | the engine: up, and it burns fuel |
| **RUN/STOP** + **RESTORE** | back to the start screen, at any time |
| a **second fire button** (wired to POT X or POT Y, C64GS style) or **RETURN** | shoots the two guns on the wings |

The stick and the keys work together, so the whole game can be played on the keyboard. (On the real
machine a pushed stick also selects keyboard columns, so a stick and a key held at the same moment can
show a phantom key; use one or the other at a time.)

## How to play

- The shots fly where the nose points, up to eight in the air, so a tilted craft shoots into the
  ground. They destroy nothing yet.
- Saucers turn over the land, with a shadow on the ground, and climb and sink at random, into your way too:
  the small ones fast, the big ones slowly. They are the first
  enemies. They come in three sizes, they are solid (flying into one is a crash) and three shots
  bring one down: it implodes and bursts into sparks, the bigger the saucer the bigger the burst.
  They are back after the next crash. A saucer shot down scores 300 (the small ones, the hardest to
  hit), 200 or 100 (the biggest). A crashed craft implodes and bursts too.
- The radar's dots point to the nearest pad not visited yet. The nine numbers in the top row
  (`PLATFORMS 123456789`) show which pads are done (green) and which are not (red); the next one is white.
- Land on a pad, gently and nearly level; anything else is a crash. In the bottom row `ALT` is the
  height over the ground under the craft (0 = standing), green high up, yellow and then red as it
  nears 0; the two speeds (`HSP` sideways, `VSP` up or down) are green when they are low enough to
  touch down.
- Standing on a pad fills the tank. The fuel gauge (`FUEL`, all the way to the right edge) is in the
  second row from the bottom.
- A new pad scores 100, plus the fuel left, plus a bonus for being quick. You have three lives.
  The score has five digits (it wraps at 65536).
- All nine pads visited: a surprise at the end of the game. **SPACE** or **fire** leaves it.
- After a game won or lost the high scores come up: enter three letters with the stick (up, down, fire) or
  the keys. **F3** on the start screen shows them. They are kept in the REU until the machine is switched off.
- **Demo**: press **F1** on the start screen (or touch no key for 10 seconds) and the craft flies itself: it shoots the saucers on its
  way and lands on two pads (a minute and a half), then the start screen comes back, which starts the demo
  again after 10 seconds. The joystick's **button**, the **=** key or **SPACE** ends it sooner (moving the stick does not). The flight is a tape of stick positions in the REU
  (`mega/demo.tape`, made by `mega/demo_pilot.py` on the reference, so it is exactly what the
  reference does).

## How it works

**Picture.** 320 x 132 pixels, each in any of the 16 colours, and no bitmap mode or sprite of the
VIC-II: the CPU writes the background colour register in step with the raster beam, one raster
line a row. This is what the 64 MHz turbo is for. The text row above the picture and the two
under it are ordinary VIC text in the game's own characters (42 hires characters, redrawable in X64 IDE);
while the picture runs, `$d011` is rewritten every line so that no bad line stops the CPU. There is
one picture buffer (`$4000-$cfff`, a page a row: 160 bytes of pixels, two pixels a byte, then up to
32 span records). Nothing in the landscape reaches its top 12 rows, so they are not shown and hold
code and tables. The game shows 25 pictures a second.

**Rendering** happens between two displays, in two phases:

1. transform, walk the polygon edges and append each row's spans to the row's list; no visible
   byte changes, so this needs no second buffer;
2. right after a display, clear what the last picture had and fill the spans.

Flat shading with checkerboard half steps; hidden surfaces by drawing far to near (painter's
algorithm) and leaving out back faces.

**World.** 512 x 512 tiles. Only a coarse map of 128 x 128 points is stored, in the REU; the
corners in view are made from it while flying (bilinear, a little noise, flat pads laid over).
The view is 12 x 12 tiles with a fixed camera direction that follows the craft.

**Objects.** Not stored: a hash of each block of 4 x 4 tiles decides whether it has a tree, house,
tower or rock, on which tile and in which of three sizes. They have walls and roofs with their own
colours, and the craft crashes into them.

**Craft.** A flat shaded model of polygons in the same picture, hidden by nearer land; its exhaust
is particles. The physics (thrust, gravity, drag) runs at 50 steps a second.

**Around the view.** One text row above the picture (`lives  PLATFORMS 1..9  SCORE 00000`) and two under
it (`FUEL [gauge]` and `ALT 000   HSP 040   VSP ^015`), a
radar in the top left corner copied straight from the REU, and three SID voices: engine, warnings
and tunes.

## Source

Python specifies, the 6502 follows: every part is first written in Python with integer math only,
and the assembler version has to match it pixel for pixel.

| in `mega/` | what | specification |
|---|---|---|
| `land.asm` | the game: main loop, start up, memory map | `ref_land.py` |
| `draw.asm` | camera, landscape, craft | `ref_land.py` |
| `engine.asm`, `tri.asm` | the display, clear and fill, polygons into span lists | `ref_land.py` |
| `world.asm` | world, radar | `world.py` |
| `objects.asm` | trees, houses, towers, rocks | `objects.py` |
| `saucers.asm`, `saucer_hit.asm` | spinning saucers over the land, crashing into them, shooting them down | `ref_land.py` |
| `flight.asm`, `plume.asm` | physics, exhaust | `ref_land.py` |
| `mission.asm` | pads, score, the text rows | `mission.py` |
| `lowcode.asm` | code in the stack's page and in page 3: the saucer's points, the demo's tape player | `test_land.py` |
| `hiscore.asm` | the high scores | `test_over.py` |
| `victory.asm` | the surprise at the end of the game | `ref_victory.py`, `test_victory.py` |
| `pack.py`, `unpack.asm` | the packer of the world's data | |
| `demo_pilot.py` | the autopilot that records `demo.tape` | |
| `start.asm` | the start screen: what the machine is; the display's waits for NTSC | `test_start.py` |
| `sound.asm`, `sound_hud.asm` | sound | `sound.py` |
| `gen_land.py` | tables, maps and characters (`land*.inc`) | |
| `gen_ide.py`, `ide_import.py` | the characters to X64 IDE (`art/hud.web64proj`) and back | |

The game also uses `lib/`, `craft_math.asm`, `gen_data.py` and `ref/lander*.py` from the earlier
stages. The other programs in `mega/` (`proto`, `hires`, `shires`, `wide`, `ships`) are the
experiments that led to the picture above.

## Build and test

With 64tass and Python 3:

```
python mega/gen_land.py
64tass -a -q mega/land.asm -o c64hover.prg
```

Testing, measured speed and uploading to the Ultimate: [docs/TESTING.md](docs/TESTING.md).

The earlier stages (cube, ships, model viewer, the sprite based lander) with their measurements:
[docs/HISTORY.md](docs/HISTORY.md). The working rules of the project are in
`CLAUDE.md` (its design section describes the first engine, not the game).

## License

The code is under the MIT License (`LICENSE`). The ship models in `models/oolite/`
come from [Oolite](https://github.com/OoliteProject/oolite) and **are not MIT**: they
stay under CC BY-NC-SA 3.0 (attribution, non commercial, share alike), and so do the
data generated from them and any `viewer.prg` built with them. See
`models/oolite/ATTRIBUTION.md`. The game does not use them.
