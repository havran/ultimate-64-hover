# Earlier stages

The notes of the stages that led to the game (`mega/`, see the [main README](../README.md)):
cube, ships, model viewer and the sprite based lander in the root folder. Kept **as written at
the time**: the numbers and statements were not checked again, and paths are relative to the
repository root.

## Programs

- `cube.prg` (`main.asm`, spec `ref/raster.py`): one cube, steps A and B.
- `ship.prg` (`ship.asm`, spec `ref/scene.py`): step C, three ships of an original
  design ("Jastrab"), 16 bit screen coordinates, clipping at all four screen edges,
  ships sorted far to near. `ship5.prg` and `ship8.prg` are the same with
  `-D NOBJ=5` and `-D NOBJ=8`.
- `viewer.prg` (`ship.asm -D VIEWER=1`, spec `ref/models.py`): **F1** shows the next
  of 21 models, the name is in the top left corner. **+** and **-** change the number
  of ships (1 to 8): the first one stays in the middle, the added ones fly behind it
  and show the following models. 20 models are the
  `*_redux` files of [Oolite](https://github.com/OoliteProject/oolite) (CC BY-NC-SA
  3.0, see `models/oolite/ATTRIBUTION.md`, **non commercial use only**), the last one
  is Jastrab. Model data is at `$4400-$5fff`.

- `lander_*.prg` (`lander.asm`, spec `ref/lander.py`): landscape measurement, see
  "Lander" below; `lander_v2_d_cut5.prg` is the current choice,
  `lander_joy.prg` the same view flown with a joystick.

All show a frames per second counter in the top right corner. **SPACE** toggles
between flipping in step with the display and free running (tearing, and the
animation speeds up because it advances per rendered frame).

Shared code is in `lib/`.

## How to build (Windows)

You need:

- **Python 3.8 or newer** on the PATH (building uses only the standard library).
- **64tass** (used: 1.60.3243), from <https://sourceforge.net/projects/tass64/>.
  Put `64tass.exe` into `tools\64tass\`, or anywhere on the PATH for `build.ps1`
  (the tests look in `tools\64tass\` only).

Then, in this folder:

```
pwsh -File build.ps1
```

It runs the two generators (`gen_data.py`, `gen_ship.py`) and assembles `cube.prg`,
`ship.prg`, `ship5.prg`, `ship8.prg` and `viewer.prg`. All of them have a BASIC
stub: load and `RUN`, or "Run PRG" on the Ultimate. They need the Ultimate's turbo
to run smoothly; on a stock C64 they work but slowly.

By hand, the same is:

```
python gen_data.py
python gen_ship.py
tools\64tass\64tass.exe -a -q main.asm -o cube.prg -l cube.lbl
tools\64tass\64tass.exe -a -q ship.asm -o ship.prg -l ship.lbl
tools\64tass\64tass.exe -a -q ship.asm -D NOBJ=8 -o ship8.prg -l ship8.lbl
tools\64tass\64tass.exe -a -q ship.asm -D VIEWER=1 -o viewer.prg -l viewer.lbl
```

Switches: `-D NOBJ=n` (ships), `-D VIEWER=1` (model viewer), `-D MODEL=n` and
`-D STARTN=n` (viewer: model and ship count at start), `-D TEST=1` (test harness),
`-D PRECALC=1` (stage A, geometry from a table), `-D STOPAT=n` (freeze on frame n),
`-D TURBO=v` (value written to `$d031`, default `$8f` = fastest speed without
badline timing, 0 = do not touch), `-D SHOWFPS=0` (no counter), `-D FREERUN=1`
(start without sync). `64tass` ignores letter case, so a switch must not share its
name with a variable.

## Tests

The tests run the programs in the py65 6502 emulator and compare every pixel with
the Python reference in `ref/`. Install py65 (used: 1.2.0) with
`pip install py65`, or locally: `pip install --target tools\py65 py65==1.2.0`.
VICE (used: GTK3VICE 3.10) is only needed for `vice/run_vice.py`; set the
`VICE_DIR` environment variable to its folder.

```
python run_test.py              # cube: pixel compare, cycles (--profile)
python run_ship_test.py         # ships: pixels, colours, clipping (--quick, --profile)
python run_viewer_test.py       # viewer: all models, ship counts, keys (--quick)
python vice/run_vice.py         # real VIC setup in VICE (--ship, --nosync, --ntsc, --precalc)
python vice/run_vice.py --viewer --model=3 --count=4 0 40
python run_lander_test.py       # landscape: pixels, screen RAM, cycles (--profile, --budget, --grid=10x8)
python run_lander_joy_test.py   # joystick camera: scripted flight (--budget: random places and heights)
python vice/run_lander_vice.py  # landscape in VICE on Linux, stub ROMs (--cells, frames)
```

## Run on the Ultimate

```
pwsh -File run_ultimate.ps1                     # ship.prg, measures frames/s
pwsh -File run_ultimate.ps1 -Prg lander_v1.prg  # any other program
```

The network password comes from `ULTIMATE_PASSWORD` in the environment or in a
`.env` file (`-EnvFile`, default `.env` next to the script, then the development
folder); otherwise the script asks for it.

`$d031` only works when "Turbo Control" is "U64 Turbo Registers" or "TurboEnable
Bit". The script switches it through the REST API (current setting only, not saved
to flash; `-KeepSettings` skips that).

## Results (13 Dec 2026)

Measured with py65 at 1 MHz, without VIC cycle stealing:

| build | frames checked | cycles/frame avg / max |
|---|---|---|
| A (precalculated geometry) | 66 | 121002 / 147839 |
| B (6502 transform) | 256 animation + 332 other orientations | 143608 / 173822 |

A and B averages cover different frame sets (64 and 256 frames).
Worst frame of B needs 8.8x turbo for 50 Hz (PAL), 10.2x for 60 Hz (NTSC). **Estimate**:
badlines and real turbo timing are not included.

Profile of B (64 frames): clear 29 %, row setup 20 %, edge walk 12 %, masked edge
bytes 11 %, multiply 10 %, full byte stores 9 %, vertex transform 5 %, rest 4 %.

VICE 3.10 (PAL and NTSC, real ROMs): screenshots match the reference with 0 wrong
pixels in both buffers, autostarted through the BASIC stub.

### Real hardware

Ultimate 64-II, firmware 3.15a, PAL (13 Dec 2026): `cube.prg` with `TURBO=$8f`,
`$d031` reads back `$8F`, **521 frames in 10.40 s = 50.1 frames/s**, so every PAL
frame gets a new render. Measured from the frame counter at `$0003`; the picture
itself (tearing, timing bar) was not checked by the test. NTSC and a 48 MHz U64
were not run.

## Step C results (py65, 1 MHz, without VIC cycle stealing)

| ships | frames | polygons avg / max | cycles/frame avg / max | turbo needed PAL / NTSC (estimate) |
|---|---|---|---|---|
| 1 | 128 | 8 / 13 | 235845 / 279603 | 14.2x / 16.4x |
| 3 | 256 | 23 / 33 | 483508 / 556331 | 28.3x / 32.5x |
| 5 | 128 | 41 / 51 | 735081 / 853185 | 43.4x / 49.9x |

All frames match `ref/scene.py`, as do 600 random poses and 791 arbitrary polygons
with 3 to 8 vertices. VICE: 0 wrong pixels (PAL, and NTSC in free running mode).
Profile (3 ships): 8x8 multiply 19 %, row setup 15 %, edge walk 12 %, edge setup
9 %, masked bytes 9 %, clear 8 %. A fast 8 bit path in the edge division took edge
setup from 101k to 46k cycles.

### Real hardware (Ultimate 64-II, firmware 3.15a, PAL, 64 MHz, 13 Dec 2026)

| program | synced | free running (on screen counter, 5 samples 1 s apart) |
|---|---|---|
| `ship.prg`, 3 ships | 50 (526 frames in 10.51 s) | 125 to 131 |
| `ship5.prg`, 5 ships | 50 (522 frames in 10.41 s) | 79 to 90 |

The samples cover only part of the animation loop, so they are not the minimum or
average over it. The picture (tearing) and the SPACE key were not checked by the
script.

Limits: the hull of one ship is convex (no face sorting inside a ship), ships are
ordered by their centre, and nothing may cross the near plane.

## Step E: a colour ramp per ship (`-D COLOR=1`, default in `ship.asm`)

Color RAM stays white; the two other colours of each 8x8 cell come from screen RAM,
which is double buffered with the bitmap. Every ship records the column range it
touches in each character row and paints those cells. Screen RAM is never cleared,
because colour is invisible in an empty cell. Ramps: grey, blue, red, green, orange.

Where ships overlap inside a cell, the nearer ship's colours win. Measured in the
reference over 256 frames: 1.0 % of the coloured pixels change colour with 3 ships,
1.9 % with 5 (worst frame 189 pixels of 16000).

py65, 1 MHz, max cycles/frame: 1 ship 291745, 3 ships 577827, 5 ships 885754
(about 4 % over the grey version). All frames match the reference, screen RAM of
both buffers included. VICE shows the reference pixels in the exact `colodore`
palette colours.

Real hardware (Ultimate 64-II, 3.15a, PAL, 64 MHz, 13 Dec 2026), with colour:

| program | synced | free running (5 samples) |
|---|---|---|
| `ship.prg`, 3 ships | 50 (523 frames in 10.40 s) | 120 to 127 |
| `ship5.prg`, 5 ships | 50 (520 frames in 10.37 s) | 77 to 85 |

The picture was checked by eye on the machine and looked fine.

## Step D: speed (py65, 1 MHz, max cycles/frame)

| ships | before (step E) | after |
|---|---|---|
| 1 | 291745 | 195090 |
| 3 | 577827 | 392928 |
| 5 | 885754 | 607672 |
| 8 | - | 884515 |

The cube dropped too (animation max 171794 to 160505), from the faster span fill.
All tests of both programs match their reference; VICE shows the reference pixels
for 3 and 8 ships.

Real hardware (Ultimate 64-II, 3.15a, PAL, 64 MHz, 13 Dec 2026):

| program | synced | free running (5 samples) | before step D |
|---|---|---|---|
| `ship.prg`, 3 ships | 50 (522 frames in 10.41 s) | 176 to 191 | 120 to 127 |
| `ship8.prg`, 8 ships | 50 (522 frames in 10.40 s) | 74 to 84 | - |

What changed, by size of the gain:

- Vertex transform (`transform.asm`): the matrix is constant for a ship, so its
  elements are patched into quarter square table reads.
- Edges: the side (left or right) follows from the edge direction, so there is no
  min/max per row and no row initialisation; unclamped edges use 8.8.
  `ref/scene.py` does the same, which changed 66 pixels over 256 frames of five
  ships compared with the previous reference.
- Division: the integer part is skipped for steep edges, fraction bits unrolled.
- Span fill: edge bytes inline, masks and columns from tables by x.
- Clearing: only the cell runs that the previous frame in that buffer drew
  (lists at `$0200-$07ff`), not all 8000 bytes.

## Model viewer (`viewer.prg`)

py65, 1 MHz: every model matches the reference in all 256 frames, switched with a
simulated F1; worst frame 264788 cycles (transporter). VICE shows the reference
pixels. On a real Ultimate 64-II F1 and the models were checked by eye and work.


Real hardware (Ultimate 64-II, 3.15a, PAL, 64 MHz, 13 Dec 2026): 50 synced (526
frames in 10.50 s), 443 to 463 free running (5 samples, first model, cobra3).
F1 does not toggle free running. An earlier run gave mixed numbers because keys
were pressed while it measured.

Ship count keys (added after that run): py65 emulates the keyboard matrix, checks
all counts and 256 frames with 8 ships; worst frame with 8 ships 761394 cycles.
VICE shows the reference pixels with 1, 5 and 8 ships. On the real Ultimate 64-II
both keys work (checked by hand), and with 8 ships the on screen counter stays at 50
(reported by the user, watched by eye).

## Speed, second round (py65, 1 MHz, cycles per frame)

| Ships | Average before | Average now | Worst before | Worst now |
|---|---|---|---|---|
| 1 | 150649 | 139507 | 195090 | 186590 |
| 3 | 334814 | 300005 | 392918 | 363947 |
| 5 | 511512 | 454814 | 607660 | 565477 |
| 8 | 768056 | 673765 | 884498 | 800584 |

256 frames each, both versions measured the same way, without the first frame (it
holds the start up code). What changed:

- **Visibility in model space** (`transform.asm`): a face is drawn if the camera is
  in front of its plane, and only the vertices of those faces are transformed. The
  reference changed with it (`CULL_MARGIN` in `ref/scene.py`), so the picture is not
  identical to the first build. The old test looked at the first three projected
  vertices only and dropped visible faces where those were almost in a line (seen on
  viper and thargoid). The new one also lets through faces that are just about edge
  on: the filler draws nothing for a face that really is turned away.
- **No vertex copies**: the polygon code reads the screen coordinates through the
  face's index list.
- **Slope table**: edges with dx < 64 and dy < 32 (97.7 % of them with 8 ships) read
  floor(dx * 256 / dy) from a 4 KB table at `$8000-$8fff`, built at start. Same
  result as the division, no change of the picture.

Real Ultimate 64-II, `ship8.prg` (13 Dec 2026): 50 frames/s synced (523 frames in
10.42 s), 88 to 93 free running (5 samples); the first build ran at 74 to 84.

## Lander: landscape, step 1

A measurement, not a game: how much a landscape in the style of the classic hover
games costs per frame in this engine, and how to colour it. Own design (height
formula, colours, path); only the general technique is taken from the genre.

Files: `ref/lander.py` (spec), `gen_lander.py` (tables, maps), `lander.asm`,
`run_lander_test.py` (py65), `vice/run_lander_vice.py` (VICE, stub ROMs).
The demos above are unchanged: `cube`, `ship`, `ship5`, `ship8` and `viewer.prg`
build byte for byte the same (checked by SHA1).

### What it draws

- Grid 12 x 10 tiles (13 x 11 corners), `-D TILESX`, `-D TILESZ` (with
  `python gen_lander.py X Z`). Rows back to front, in a row the outer tiles first and
  the tile under the camera last; two triangles per tile, both with the tile's level.
- **Camera with a fixed orientation** (only moves). Assumption: the deep dives on
  lander.bbcelite.com could not be read from the sandbox (the proxy reset the
  connection), so this is not checked against the original. Because nothing turns,
  a row of corners has one depth: 1/z once per row from a 512 byte table, x by adding
  `TILE * r` per column (24 bit), y = `(CAMH - h) * r >> 8` by quarter squares with
  r patched into the code once per row. The horizon comes from the centre of the
  projection (CY = -20), not from a tilt. Projection costs about 2 % of the frame.
- Height map 64 x 64 at `$9000` (128 x 128 would need 16 KB, which does not fit next
  to both VIC banks and the tables): a sum of four sines, below 0 cut to the sea, a
  3 x 3 tile pad on the path. Tile map 64 x 64 at `$A000`: class (land, sea, pad) and
  level, computed once, since light and view direction are fixed. Land level: from
  the slope of the front edge (rising to the right is lit) and the height.
- Camera path: 256 frames, x and z in 8.8 tile units, crossing fractions of tiles,
  sea and the pad.
- **Back faces**: the filler takes the side of an edge from its direction, so a
  triangle facing away draws nothing at no cost. Drawing them as well (vertex order
  turned) changes no pixel in all 256 frames (Python reference, measured: on average
  0.3 such triangles per frame); the camera is above the land, so nearer land always
  covers them.

### Colour variants

- **V1** (`CELLS=0`): black background, screen RAM `$95` (brown, green) everywhere,
  color RAM light green. Sea and pad are only other dither levels.
- **V2** (`CELLS=1`): screen RAM per cell, double buffered (`$4000` / `$C000`),
  color RAM stays light green. A cell takes the class (land brown/green, sea blue/light
  blue, pad dark grey/grey) of the triangle that last drew its centre pixel
  (4c+2, 4r+2), land where nothing did. This is a cheap stand-in for "what covers most
  of the cell". The bitmap is the same as in V1, so the difference is only the colour.
- The Ultimate's own RGB palette (said to be changeable at run time) is not used.
  Whether the documentation for firmware 3.15a mentions it: **not checked**, the
  documentation host is not reachable from the sandbox.

### Measurements (py65, 1 MHz, no VIC cycle stealing, 256 frames, 12 x 10)

| Variant | avg cycles/frame | max | PAL needs | NTSC needs | load at 48x PAL | at 64x PAL | stock C64 |
|---|---|---|---|---|---|---|---|
| V1, clear drawn cells | 977 182 | 1 112 558 | 56.6x | 65.1x | 118 % | 88 % | 0.9 fps |
| V2, clear drawn cells | 1 038 047 | 1 180 583 | 60.1x | 69.1x | 125 % | 94 % | 0.8 fps |
| V1, clear all | 984 211 | 1 123 278 | 57.1x | 65.7x | 119 % | 89 % | 0.9 fps |
| V2, clear all | 1 042 266 | 1 187 344 | 60.4x | 69.5x | 126 % | 94 % | 0.8 fps |

V2 colour: 1.11 % of the `%01`/`%10` pixels have the wrong colour on average, 5.16 %
in the worst frame (coast and pad edges, mostly in the far rows with small tiles).
V2 costs about 6 % more cycles (painting the centres 5 %, colour reset in the clear).

Grid sizes, V1, clear drawn cells, worst of 256 frames (py65, measured; build
before the `$00` setup moved the code by 8 bytes, which changes the counts by less
than 0.1 %). 10 x 8 also passes the pixel test (64 frames, V1 and V2; V2 wrong
colour 0.63 % average, 1.67 % worst):

| Grid | avg | max | PAL needs | NTSC needs |
|---|---|---|---|---|
| 12 x 10 | 977 524 | 1 112 989 | 56.6x | 65.1x |
| 12 x 9 | 906 863 | 1 040 970 | 53.0x | 60.9x |
| 12 x 8 | 829 545 | 975 730 | 49.6x | 57.1x |
| 10 x 10 | 831 643 | 973 994 | 49.6x | 57.0x |
| 10 x 8 | 705 479 | 847 564 | 43.1x | 49.6x |
| 8 x 8 | 570 702 | 705 056 | 35.9x | 41.2x |

Estimate from these (VIC badlines and real turbo not included, both cost extra):
at 48 MHz PAL 50 Hz the largest of these grids is **10 x 8**; at 64 MHz (the speed
`ship8.prg` ran at on the Ultimate 64-II) 12 x 10 V1 fits with 12 % reserve and V2
with 6 %. NTSC 60 Hz at 64 MHz: 10 x 8 (77 %), 12 x 10 does not fit. A stock C64 at
1 MHz would show about one frame per second.

Profile, V1, 64 frames (py65):

| Routine | cycles/frame | share |
|---|---|---|
| fill: row setup | 204 051 | 20.8 % |
| edge setup and division | 192 610 | 19.6 % |
| fill: masked edge bytes | 183 504 | 18.7 % |
| edge walk | 139 267 | 14.2 % |
| triangle setup (y range, clamp) | 112 987 | 11.5 % |
| fill: full byte setup | 62 371 | 6.3 % |
| clear | 36 509 | 3.7 % |
| projection | 21 125 | 2.1 % |
| tile loop | 15 451 | 1.6 % |
| fill: full byte stores | 15 121 | 1.5 % |

V2 adds "colours (screen RAM)" 52 058 cycles (5.0 %) and about 8 000 in the clear.
The cost is overhead per triangle, per edge and per row span, not area: 240 small
triangles, 720 edges, short spans; the full byte stores are only 1.5 %.

**Clearing**: the frame draws 613 of 1000 cells on average, but only 35 (max 81)
hold pixels from the last use of the buffer that the new frame does not cover
(Python, measured). Clearing only the drawn cells saves just 0.7 % against a full
clear; a clear of only the uncovered part could save most of the 3.7 %, which is
not the first thing to do.

### VICE (PAL, x64sc 3.7.1, stub ROMs)

`python vice/run_lander_vice.py 112 113` and `--cells`: 0 wrong pixels in buffer A
(frame 112, pad and sea in view) and buffer B (frame 113), V1 (4 colours) and V2
(8 colours). The stub KERNAL does not set the CPU port direction (`$00`), so
`lander.asm` sets `$00 = $2f` itself; without it `$A000` stays BASIC ROM in VICE.

### Recommendation

- **V1 for now, V2 later.** V2 costs 6 % and 1 % of the pixels get a wrong colour,
  but sea and pad look much clearer. Use V2 once the speed work below is done.
- **Grid 12 x 10** at the Ultimate's 64 MHz on PAL (to be confirmed on the machine),
  10 x 8 if 48 MHz or NTSC must work.
- **Optimise first** the per triangle overhead, not the stores:
  1. One polygon per tile (a quad) instead of two triangles: half the fills and
     triangle setups and 4 instead of 6 edges (estimate: about 35-40 % less). It
     must be checked in the reference how often a projected tile is not convex.
  2. Walk every edge once: neighbouring tiles share edges, now each is divided and
     walked twice.
  3. A cheaper row setup for short spans (one or two bytes).

## Lander: step 2 (quads, view, fog, cut)

### One quad per tile

`ref/lander.py` draws a tile as one polygon (front left, back left, back right, front
right) instead of two triangles; `lander.asm` sets `plimit = 4`. Same colour for both
halves, so a convex quad gives exactly the pixels of the two triangles.

- **Not monotone in y** (back left and front right both strictly above, or both
  strictly below, front left and back right): the filler takes an edge's side from
  its direction, so such a quad left rows unfilled. Seen on the Ultimate as a black
  line in view "d" (3 frames, 17 pixels in the Python reference). These tiles are
  drawn as two triangles (`split()`, `monotone` in `lander.asm`, about 2.6 % of the
  frame): 33 of 43 008 tiles in view "d", 7 in view "a"; then no holes in either view
  (Python, 256 frames, measured).
- Against step 1 the picture differs in 5 pixels (view "a") and 27 pixels (view "d")
  over 256 frames, where a quad is not convex.
- **Speed** (py65, view "a", 12 x 10, 256 frames, V1): worst frame 1 113 k ->
  747 k cycles (-33 %), average 977 k -> 652 k. V2: 1 181 k -> 792 k.

### View "d" (chosen)

`VIEWS` in `ref/lander.py`; `python gen_lander.py TILESX TILESZ CY CAMH FOGROWS CUTROWS`.

| View | CY | CAMH | rows | below the horizon (top / centre / bottom of the screen) |
|---|---|---|---|---|
| a (step 1) | -20 | 243 | 10 | 12 / 36 / 51 degrees |
| d | 5 | 170 | 12 | -3 / 25 / 44 degrees |

The camera still does not tilt: CY only shifts the centre of the projection. Rows
reach z = 512, so the 1/z table has a third page (`recipz2`). View "d" first had 14
rows; 12 look nearly the same (only the far edge is a little lower) and are 11 %
cheaper on average, 9 % in the worst frame (py65, V2: 667k/779k -> 594k/708k).

### Fog and cut

- **Fog**: the new far row pops in when the camera crosses a tile. The last
  `FOGROWS` rows (default 2) fade in from black: level * (q + 1) >> 4 with the fog
  step q = (TILESZ - 1 - k) * 16 / FOGROWS + fz >> log2(2 * FOGROWS), from a 17 x 16
  table patched once per row. Costs next to nothing.
- **Cut**: the near edge of the grid shows at the bottom of the screen. `CUTROWS`
  character rows at the bottom are not drawn (`SCRBOT` in `poly16.asm`, default 100,
  so `ship.asm` builds byte for byte the same) and are black in screen and colour RAM:
  room for a panel later. Chosen: 5 rows (20 logical rows), view 160 x 80.

### Measurements, `lander_v2_d_cut5.prg` (view "d", 12 x 12, V2, fog 2, cut 5)

py65 (1 MHz, no VIC cycle stealing, 256 frames): pixels, corners and screen RAM exact
in all four builds (`run_lander_test.py --view=d --cut=5`).

| Variant | average | worst frame | load at 48x, PAL (estimate) | at 64x |
|---|---|---|---|---|
| V1 | 562 204 | 672 217 | 71 % | 53 % |
| V2 | 593 594 | 708 288 | 75 % | 56 % |

V2 has 1.64 % of the %01/%10 pixels in a wrong cell colour on average, 9.89 % in the
worst frame.

VICE 3.10 (Windows, PAL, stub ROMs):
`python vice/run_lander_vice.py --view=d --cut=5 112 113` and `--cells`: 0 wrong
pixels in buffer A (frame 112) and B (frame 113), V1 (4 colours) and V2 (8 colours).

Real Ultimate 64-II (firmware 3.15a, PAL, 14 Dec 2026), 50 frames/s synced at every
setting below; free running, 5 samples:

| `$d031` | speed | badlines | frames/s free running |
|---|---|---|---|
| `$8f` | 64 MHz | off | 97 to 112 |
| `$8e` | 48 MHz | off | 73 to 83 |
| `$0e` | 48 MHz | on | 67 to 78 |

The speed can be changed while the program runs, by the program itself or through the
API (`PUT /v1/machine:writemem?address=d031&data=8e`, with "Turbo Control" on "U64
Turbo Registers"). Tried live: `$8c` (32 MHz) 51, `$8a` (20 MHz) 36 free running.
Elite-II speed index 0-15: 1, 2, 3, 4, 6, 8, 10, 12, 14, 16, 20, 24, 32, 40, 48,
64 MHz; bit 7 = 1 turns badline timing off ([documentation](https://1541u-documentation.readthedocs.io/en/latest/config/turbo_mode.html)).
The original U64 has another table and ends at 48 MHz (not tried here).

## Lander: step 3, joystick camera (`lander_joy.prg`)

`-D JOY=1`: the camera is flown with a joystick in port 2 instead of following the
fixed path (which stays the default and builds byte for byte the same).

- **Up / down**: forwards / backwards. **Left / right**: sideways. With inertia:
  +2 per frame while held, -1 per frame when released, at most 48 (tile units / 256
  per frame). **Fire + up / down**: camera height 110 to 230 (highest hill 85); fire
  also stops the flight forwards or backwards at once, so the height changes in place.
  Height may move to the keyboard later.
- The camera does not turn. It starts with the pad in view; the map wraps around.
- `joyinj` ($cb) is ANDed into the joystick port, so a 0 bit presses a direction:
  used by the tests, by the VICE check, and usable through the Ultimate's API
  (`PUT /v1/machine:writemem?address=00cb&data=fe` holds "up", `ff` releases).
- Movement is per rendered frame: at 25 frames/s the camera would fly at half speed.

`run_lander_joy_test.py` (py65): a scripted flight of 512 frames through every
direction, both height limits and the wrap of the map; camera state, corners, bitmap
and screen RAM exact (cycles average 591 966, worst 751 491). `--budget` measures
random places and heights. VICE: `python vice/run_lander_vice.py --joy --cells
--view=d --cut=5`, 0 wrong pixels. Real Ultimate 64-II, `$d031` = `$8f`: 50 frames/s
synced while flown through the API, 107 free running at the start position. A real
joystick has not been tried yet.

Worst case by camera height (py65, V2, 120 random places each; load is an estimate,
PAL, VIC badlines not included):

| height | average | worst | load of the worst at 48x | at 64x |
|---|---|---|---|---|
| 110 | 664 505 | 765 020 | 81 % | 61 % |
| 140 | 666 836 | 751 980 | 80 % | 60 % |
| 170 | 618 923 | 693 016 | 73 % | 55 % |
| 200 | 554 981 | 632 932 | 67 % | 50 % |
| 230 | 488 769 | 564 400 | 60 % | 45 % |

## Lander: step 4, the craft (`lander_craft.prg`)

`-D JOY=1 -D CRAFT=1` (spec `ref/lander_ship.py`, code `craft.asm`, tables
`gen_craft.py`). An own design: a hexagonal disc with a dome, two windows in front,
two small nozzles at the back.

- **Four multicolor sprites** (2 x 2, 24 x 42 sprite pixels), drawn at run time into
  the back buffer's VIC bank (`$4400` / `$c400`): rotate 24 points, back face test,
  flat triangles in white, light and dark grey. The landscape keeps all its colours,
  and the craft has twice the vertical resolution of the bitmap. Nothing is
  precomputed per pose, so any heading and tilt costs the same memory.
- The craft stays at one screen position, 55 under the camera; **the camera follows
  it**. Over high ground the camera rises so that the craft clears it by 12.
- **The shadow** is a black quad on the ground, in the bitmap, drawn after the tile
  row of its nearest point, so nearer hills cover it. The sprites are always in front
  of the landscape.
- **Steering** (same joystick as step 3): the craft turns towards the flight
  direction by 8/256 turn per frame and tilts its nose down (up to 16/256) while
  pushed; released, it keeps the heading and levels out.
- The code and its tables are at `$4500`-`$4fff`.

`run_craft_test.py` (py65): a scripted flight of 423 frames through all 32 headings,
both height limits, high ground and the wrap; camera, heading, corners, bitmap,
screen RAM and all 256 sprite bytes exact. VICE: `python vice/run_lander_vice.py
--craft --cells --view=d --cut=5`, 0 wrong pixels (sprites included). Real Ultimate
64-II, `$d031` = `$8f`: 50 frames/s synced, 95 free running at the start position
(107 without the craft); steered through the API, the sprite bytes read back equal
to the reference. A real joystick, NTSC and 48 MHz have not been tried.

Cycles (py65, V2, 60 random places per camera height, random heading, tilt 16; load
is an estimate, PAL, VIC badlines and sprite fetches not included). The craft costs at
most 16 700 for rotation and shadow points and 48 400 for the sprites, plus the
shadow's two triangles.

| height | average | worst | load of the worst at 48x | at 64x |
|---|---|---|---|---|
| 110 | 738 982 | 834 554 | 88 % | 66 % |
| 140 | 727 065 | 797 622 | 85 % | 63 % |
| 170 | 679 300 | 739 427 | 78 % | 59 % |
| 200 | 611 473 | 691 263 | 73 % | 55 % |
| 230 | 543 206 | 627 197 | 66 % | 50 % |

## Lander: step 5, flying (`lander_fly.prg`)

`-D JOY=1 -D CRAFT=1 -D FLY=1` (spec `ref/lander_fly.py`, code `fly.asm`).

- **Joystick**: the directions turn and tilt the craft, and the tilt pushes it that way
  by itself, so a leaning craft keeps flying where it leans. **Fire is only the engine
  for going up.** On the ground nothing slides until fire lifts the craft. Switch autofire off.
- **Physics**, per rendered frame: gravity, thrust, a drag of 1/64 on every velocity
  (so the speed has a limit, about 6 tiles/s sideways), ceiling at height 175.
- **Landing**: only on the pad, slowly (down and sideways) and almost upright. Anything
  else is a crash: the craft tumbles and flashes for 1.5 s and starts again on the pad.
- **Camera**: follows the craft and never goes below height 140; nearer the ground the
  craft moves down on the screen to its shadow, drawn from the steeper angle (up to
  100 below the camera).
- The panel with fuel, height, speeds and score is in step 6.

`run_fly_test.py` (py65): 1221 frames with 2 landings, 7 crashes (falling, hard,
sliding, tilted, on hills, into the sea) and 7 new starts; state, sprite height,
corners, bitmap, screen RAM and sprites exact. Cycles average 682 163, worst 762 983
(61 % of a PAL frame at 64x, 81 % at 48x; estimate, no badlines or sprite fetches).
VICE: `python vice/run_lander_vice.py --fly --cells --view=d --cut=5`, 0 wrong pixels
standing, climbing and high up (the flashing after a crash is not in this check). Real
Ultimate 64-II, `$d031` = `$8f`: 50 frames/s synced, 84 free running on the pad; flown
through the API: take off, flight, crash and new start. NTSC has not been tried.

## Lander: step 6, the panel (`lander_fly.prg`)

Stage 4 of the Lander plan (below). Spec `ref/lander_panel.py`, code `panel.asm`.

- The panel stands in the five character rows that the landscape does not draw (bitmap
  rows 20 to 24), so it needs no raster split and is double buffered like the picture.
  Text is a 3 x 5 font in multicolor pixels, one glyph per cell, always pixel value `%10`:
  the colour is the low nibble of the cell's screen RAM and can change every frame.
- **FUEL** bar (16 cells, 64 pixels): green, then yellow, then red. The tank holds 16384
  units. Fire (hover) burns 4 a frame, about 82 s of fire at 50 frames/s; pushing the craft
  sideways with the stick burns 2 a frame, and the two add up. With an empty tank the
  engine is dead, no thrust at all. Standing on the pad refuels (128 a frame, about 2.5 s).
  A new start after a crash has a full tank.
- **Start screen** (`boot.asm`, `ref/lander_boot.py`, `-D BOOT=0` leaves it out; only
  `lander_fly.prg` has it): a text screen like a BIOS before the game. It measures the
  CPU clock with CIA 2 timer A (a loop of known length, timer ticks are the real 1 MHz),
  once with the turbo off and once with `TURBO` set, and prints video standard, both
  clocks, whether the turbo registers answer, the machine class and "turbo on and working"
  or why not. Classes: Ultimate 64-II (turbo max 64) from 56 MHz, Ultimate 64 (turbo
  max 48) from 40 MHz, a slower turbo, registers found but no speedup, a fast CPU with a
  fixed speed, and "stock C64 or emulator" (those two cannot be told apart). It stays
  until SPACE, any joystick direction or fire (no time limit). Measured on the Ultimate
  64-II: right after a start through the REST API (`run_prg`, which resets the machine)
  the CPU stays at 1 MHz for about 2.8 s and only then the turbo takes effect, so while
  the registers answer without a speedup it measures again every half second (up to 12
  times) and updates the screen. `run_ultimate.ps1 -SkipBoot` ends it from outside
  (`b_go`) for the frame measurement. Tests: `run_boot_test.py` (py65, 1662 measurements
  exact against the reference, all 6 machines, self test sees 3 breaks); VICE (PAL and
  NTSC): 50081 ticks (the model says 50080), "stock c64 or emulator", screen equals the
  reference; Ultimate 64-II: 62.0 MHz measured, "ultimate 64-ii (turbo max 64)", screen
  equals the reference. Not tried: an original Ultimate 64 (48 MHz), NTSC on the machine,
  a real stock C64.
- **Radar** (`ref/lander_radar.py`, `radar.asm`): a window of the tile map around the
  craft in the right eight cells of the panel (64 x 40 pixels; one tile is 2 x 2 pixels,
  so the window is 32 x 20 tiles, far is up and the window never turns). Sea blue, land
  green, high land dark green (every other tile black), the pad white. The craft's mark
  in the middle blinks black / white; when the pad is outside the window a white dot on
  the edge points to it. The map of the whole world is packed once at generation time
  (4 tiles a byte, 1 KB at `$b000`), so every frame only copies 160 bytes (twice, two
  lines a tile); the window moves a cell (4 tiles) sideways at a time and a tile at a
  time in depth, the craft's mark moves inside it. The panel texts moved left for it.
- **Exhaust** (`ref/lander_plume.py`, `plume.asm`): little dots fly out of the underside,
  drawn into sprites 4 to 7 behind the craft (a second 2 x 2 canvas, 14 lines lower, so
  the dots can fall below the craft). Hover throws 2 dots a frame straight down, a
  sideways push 1 dot a frame the other way; they live 12 frames and go white, yellow,
  dark grey. They come from an 8 bit LFSR, so the 6502 and the reference make the same
  dots. The craft code now starts at `$4600`; `$4500` holds the dots' sprite data.
- **ALT** is the height above the ground in world units (0 to 175).
- **HSP** is the faster of the two horizontal speeds / 8, **VSP** the vertical speed / 4
  with an arrow; both turn red when the craft is too fast to land (HSP over 75, falling
  faster than 50).
- **SCORE**: 100 points for each landing on the pad, once per flight, and only when the
  craft went at least 30 units above the ground (a small hop does not count). A crash
  keeps the score. It wraps at 100000.
- Cost: the panel adds 22 k cycles per frame, the exhaust 5 k and the radar 7 k (py65
  average 722 200 against 687 180 without all three, worst frame 790 011 against
  764 567). That is 63 % of a PAL frame at 64 MHz and 84 % at 48 MHz in the worst frame
  (estimates, no badlines or sprite fetches).
- **Collision**: flying into an object is a crash. Over the footprint (a margin of 2 world
  units to each tile edge for the 7/8 objects, 8 for the 1/2 ones; `fly_object` in `fly.asm`,
  `OB.height_at` in the reference) the floor under the craft is the ground plus the object's
  height, so the existing touch test applies: from the side, from above and on a roof it
  is a crash, never a landing (there are no objects near the pad). The panel's height
  counts from that floor. `object_hits` in `run_fly_test.py` flies every kind into the
  middle, the four edges (inside and one unit outside) and over the roof, bit for bit
  against the reference (333 frames); the self test breaks the object height and both
  margins and sees all three.
- `run_fly_test.py` (py65): 1778 frames exact, with the panel, the radar (the pad seen
  inside the window and on every edge and corner), the exhaust particles and their sprite
  bytes, 5 landings, 9 crashes, refuelling, an empty tank, the fuel cost of hover and of
  a sideways push, the score and its wrap. The self test breaks gravity, steering, fuel
  burn, one font pixel, the exhaust and one byte of the radar map and sees each. VICE
  `--fly`: 0 wrong pixels in frames 1, 40 and 90 including panel, radar and exhaust. Real
  Ultimate 64-II (`$8F`): 50 frames/s synced, 81 free running; the panel and radar in
  both buffers (bitmap, screen RAM, and colour RAM of the radar) read through the API
  equal the reference; fuel falls 406 a second under fire and 206 with the stick only
  (want about 400 and 200); the exhaust has 24 dots alive under fire and none a second
  after the engine stops. The coloured numbers, the dots and the radar have not been
  seen in motion on the real screen.

## Lander: step 7, objects on the ground (`lander_fly.prg`)

- **Five kinds** stand on flat land tiles (`ref/lander_objects.py`, `objects.asm`,
  `-D OBJECTS=0|1`, default on with `FLY`): box (height 30, 7/8 of the tile), pyramid (44,
  7/8), tower (a tall box: 64, 1/2 of the tile), tree (a narrow pyramid: 40, 1/2) and the tall
  tower (128, twice the tower, 1/2 of the tile; it replaces every second tower whose tile
  has all corners at height 28 or less, so that ground + 128 + the craft's gear stays under
  the ceiling of 175). A tile is 32 world units wide. The footprint is the tile shrunk about the crossing of its
  diagonals, done on the projected corners; the height is world height times the 1/z of
  the corner's tile row. The object is drawn right after its tile, so the next rows cover
  it like the landscape. A box skips its side face that points away with one compare, a
  pyramid skips a side triangle that is not clockwise with a cross product of 8 bit
  differences (the filler would draw nothing for those faces; the tests only save work).
- **Colour: no clash.** Objects change no cell colours. They are drawn with two global
  colours only, black and colour RAM (light green), in a 2 x 2 dither of 5 tones (levels
  `16 + k` of `raster.dither()`, `pat_even/pat_odd` have 21 entries in the lander). The land
  keeps its brown and green, so object edges do not recolour land pixels. The price: objects
  have no hue of their own, only five tones of black and green, and fog fades them to black.
- **Map**: 179 objects (45 boxes, 45 pyramids, 34 towers, 12 tall towers, 43 trees), flat tiles only (corner
  spread up to 6), at least 3 tiles apart and 4 from the pad. 1132 land tiles are flat
  enough; the minimum distance 1, 2, 3, 4 gives 1110, 323, 179, 118 objects. In the 12 x 12
  window there are 5.2 on average and 10 at most (reference, all camera tiles, first
  version of the map). The list is 2 bytes per object plus 192 bytes of row tables
  (`gen_lander.py`), so memory allows about a thousand in the free space under `$4000`; the
  frame budget is what limits it. (`$8000` to `$8FFF` is NOT free: `poly16.asm` builds its
  slope table there.)
- **Cost** (py65, 1 MHz, least squares over 70 camera positions, mean error about 9 000
  cycles): box about 16 000, pyramid 15 000, tower 20 000, tree 11 000 cycles. Flight test:
  average 761 753 and worst frame 864 822 cycles (without objects 722 200 and 790 011).
  Estimate: 92 % of a PAL frame at 48 MHz and 69 % at 64 MHz in the worst frame; the
  positions measured for the cost reach 952 000 cycles with 12 objects in view. The cheaper
  pyramid test was not measured on its own (the sizes changed at the same time).
- `run_fly_test.py` (py65): 1778 frames exact with the objects (bitmap and screen RAM),
  all four kinds, in the fog and out of it, boxes with 2 and 3 faces, pyramid shapes with 1,
  2 and 3 faces; the self test breaks the shade of a box and of a tree and sees both. VICE
  `--fly --view=d --cut=5 --cells`: frames 1, 40 and 90: 0 wrong pixels.
- **Worst case on the Ultimate 64-II** (`$D031` = `$8F`, `measure_positions.ps1`: it pokes the
  camera position and holds the craft there while counting frames, free running). Positions
  were picked in py65 from 80 camera positions with many objects in view; the worst is a low
  camera (craft height 85) with 12 objects: 952 680 cycles at 1 MHz. Measured on the
  machine: 64.0 frames/s there (64.5 and 65.2 in the next two worst), 69.2 at a median
  position, 78.3 at the cheapest; the same worst position with a high camera (175) 85.5.
  py65 cycles times these rates give about 61 MHz effective in both the worst and the
  cheapest case. So PAL (50) has about 22 % spare in the worst position found and NTSC
  (60) about 6 %. Not covered: it is a sample of 80 positions, the 990 067 cycle frame of the
  flight test (about 61 frames/s at that speed, estimate) was not placed on the machine, and
  the poking itself was not separated out.

## Lander: 25/30 or 50/60 pictures a second, the physics stays put

- The physics (`fly_step` and the contact with the ground) runs once per **video frame** (50 Hz
  PAL, 60 Hz NTSC). A picture that stays on screen for `pskip` video frames gets that many
  ticks (`nsteps`, `fly_ticks` in `fly.asm`; the reference is `lander_fly.fly_ticks`: `fly_step`
  applied `nsteps` times, the joystick read once per tick by the machine and constant in the
  test). So the game runs at the same speed at 25/30 and at 50/60 pictures a second; only
  the picture is coarser.
- `wait_flip` (`lib/video.asm`) flips at line 251 of the `pskip`-th video frame after the last
  flip (always at an interrupt, so no tearing) and sets `nsteps` to the video frames since
  the last flip, clamped to 1..4. A render that overruns gets more ticks, so the speed
  of the game holds even when the frame rate drops (before, everything slowed down).
- **Default: 2 = 25 (PAL) or 30 (NTSC) pictures a second** (`PICFRAMES = 1 + FLY` in
  `lander.asm`). **F1** toggles 25/30 and 50/60 while flying (`fs_f1` in `lib/fps.asm`). SPACE is
  still the no-sync switch. NTSC runs the physics at 60 ticks a second, so the game is 20 %
  faster than PAL (the usual convention, not compensated).
- Tests (py65): `tick_flights` in `run_fly_test.py` flies with 1 to 4 ticks per picture (a fixed
  pattern and fixed 3 and 4): taking off, landing in the first tick of a picture, a crash with
  the restart in the middle of a picture, falling, and a crash into the tall tower, bit for bit
  against the reference; the self test breaks the tick count and the contact in the extra ticks
  and sees both. Not tested in VICE.
- Ultimate 64-II (measured): 25.1 pictures a second synced with 2 (`nsteps` = 2), 50.0 with
  `pskip` poked to 1 (`nsteps` = 1), and **50.2, 50.0, 50.5 physics ticks a second** (`f_blink`
  counts ticks) at 2, 1, 2. The first F1 version had the wrong matrix position (port A bit 4,
  port B bit 0) and did nothing; now port A bit 0, port B bit 4, and the user confirmed on
  the machine that F1 switches.
- No-sync mode (SPACE): `nsteps` may be 0 (the picture is ready before the next video frame).
  Then the physics does nothing in that picture and the view is only redone (`craft_setup`), so the
  game keeps 50/60 ticks a second at any frame rate. Measured on the Ultimate: 78.2 renders a
  second with 50.1 ticks a second.

## Lander: the craft hides behind what is nearer

- The craft is a set of sprites, so it is always in front of the bitmap. To hide it behind
  a tall object the sprite pixels are cut away where something nearer was drawn. "Nearer" =
  drawn after the tile row of the craft's shadow (the tile rows are drawn far to near).
- Reference: `scene.on_span` is called for each row of each polygon; `lander_ship.render_world`
  sets it after the shadow is drawn and collects a cover plane (22 bitmap rows x 24 columns under
  the craft's canvas and the exhaust canvas 14 lines lower, `SH.cover`, 29 rows); `SH.cut(canvas, cover,
  below, dy)` zeroes those pixels (canvas row `y` is bitmap row `r0 + ((y + dy + parity) >> 1)`).
- 6502 (`craft.asm`): `poly16.asm` calls `mark_cover` after each polygon filled while `mk_on` is
  set (build switch `OCCLUDE = FLY`, off in the ship viewer and the panel); it ORs the span into
  an 87 byte bit plane (`cover`, `mk_any` says whether it holds anything, so an empty plane costs
  nothing). At the end of `craft_draw` `apply_cover` ANDs the sprite bytes with `ckeep[nibble]`; the
  exhaust (sprites 4 to 7) is cut the same way at the end of `plume_draw` (`apply_plume`, the cover
  rows 7 further down).
- Tests (py65): `hide_scenes` puts the craft 1, 2 and 3 tiles behind each of the five object
  kinds in two headings, with the engine on in some (113 frames; 42 with the craft cut, 62 with the
  exhaust cut); the full run has the craft cut in 128 frames and the exhaust in 62 and asserts
  at least 10 and 5; sprites and exhaust match the reference byte for byte. The self test breaks
  `ckeep`, `mk_first`, `mk_last` and the exhaust row offset and sees all four. Full run: 2384
  frames exact in 13 pieces, worst frame 1 027 289 cycles (990 251 before any cut; py65 at 1 MHz).
  VICE `--fly`: frames 1, 40, 90: 0 wrong pixels (no frame there hides the craft, so this only
  shows nothing else broke).
- Ultimate 64-II (measured, same six positions as above, free running): 63.7, 63.9, 63.7
  frames/s in the three worst (64.0 before the cut), 68.3 median (69.2), 76.7 cheapest (78.3), so
  the cut of craft and exhaust costs about 0.5 to 2 % (the measurement itself varies by about
  0.5 %). The hidden craft was not looked at on the machine by me.

## Lander: sprite multiplexer (`lander_fly.prg`)

More sprites than the VIC-II has, for bullets and enemies. The craft (4 sprites) and its exhaust
(4) already use all eight hardware sprites, but a hardware sprite is busy for 21 lines only: above
the craft, beside its top or below its exhaust it can show something else and be pointed at the
craft's picture later.

- Reference `ref/lander_mux.py`: `schedule(entries)`. An entry is (x, y, block, colour, hw). The
  craft and the exhaust are **pinned** to hardware sprites (see "Dynamic craft" below), everything else
  (`hw = None`) takes the highest hardware sprite that is free at its y: its last picture ended
  at least `GAP` = 3 lines before, and a pinned picture that comes later is not closer than 3 lines.
  A hardware sprite may have two pinned pictures in a chain (the second becomes an event).
  The result is the **prime** (registers at the start of the frame: each hardware sprite's first
  picture) and the **events** (later pictures: a raster interrupt in the line after the previous
  picture ended, y + 22, writes x, y, colour, the ninth bit of x and the sprite pointer). Entries
  that find no free sprite are dropped, as are y above 250, more than 32 entries or 16 events.
- 6502 `mux.asm` (in bank 3 at `$c740`, the VIC does not read it there): `mx_commit` sorts the
  entries by y (stable insertion sort) and builds the tables; `mx_prime` writes the registers and arms
  the first event; `mx_irq` is the one raster interrupt: it does the events (each arms the next
  line, or processes it at once if the line has come) and, at line 251, the frame count (`fps_vbl`)
  and the prime for the next frame. `craft_show` (`fly.asm`, after the flip) adds the craft and the
  exhaust and calls `mx_game` (bullets and enemies will add theirs there). `wait_flip` waits for the
  `vbl` the interrupt counts, because polling for line 251 would never see it (the interrupt
  takes that line). In no sync mode the prime comes in the middle of a frame: the events that
  have gone by are skipped for that frame, the frame interrupt is kept.
- Dynamic craft: the craft and the exhaust now use 6 hardware sprites, not 8 (`CRAFT_HW`, `mx_chw`):
  left: craft bottom 0, craft top 1, exhaust top 2, exhaust bottom 1 again (it starts 14 lines after
  the craft's top ended); right: 3, 4, 5, 4. Sprites 6 and 7 are always free for the pool, so the
  dead zone of about 13 lines at the craft's height is gone. `schedule` and `mx_commit` keep a
  second pinned y per hardware sprite (`mx_pin2`) and the second picture is an event after the first
  one ended; `screen_image` takes the piece of the craft from the block number, not from the
  hardware number. Tests: `run_mux_test.py` 319 cases (3 new: a sprite every 5 lines through the
  craft) and 5 broken bytes all detected; full `run_fly_test.py` OK (3083 frames exact); VICE
  `--fly` and `--fly --mux --shots`, frames 1, 40, 90: 0 wrong pixels. Ultimate (measured, six
  positions, the program started afresh with `run_ultimate.ps1 -SkipBoot` before each run): this
  version 63.3 / 63.4 / 63.6 worst, 67.7 median, 76.4 cheapest, the version before 63.3 / 63.5 / 63.5,
  67.8, 76.5: no difference I can measure. (A first measurement of this version, 62.2 / 62.4 / 61.7,
  65.5, 75.0, was made on a program that had been running for a long time and its state differed; I
  wrongly took it for a cost of the change. Reload the program before every measurement.) A limit found by VICE (1 MHz): two events in one line with a picture only
  2 lines later (a sprite at y = free + 3 next to another at the same line) is not finished in time;
  a first version of the test scene had this and 192 pixels were wrong, with 12 lines of slack they are
  right. The reference does not model it, so keep a few lines between pool pictures that start together.
- Not done on one sprite twice in a row without a gap (the craft's top and bottom halves on
  the same sprite): the two writes and the pointer must fall into one raster line, and at 1 MHz in
  VICE that does not work (found out: the bottom half did not show). With a gap and different
  sprites the timing is not tight: it also works at 1 MHz, so VICE, which has no turbo, checks it.
- Memory: sprite blocks 24 to 28 (`$4600`, `$c600`, generated into `mux_shapes.inc` by
  `gen_craft.py`; the shapes are `SHAPES` in the reference) pushed the craft code up, so `radar.asm`
  moved to low RAM below `$4000` (the VIC bank was full: 47 bytes left).
- Tests: `run_mux_test.py` (py65, the scheduler `mx_commit` against `schedule`): 316 cases (the craft
  with its exhaust at 7 heights, with bullets above, among and below, a crowd, all eight sprites
  pinned, ninth bit of x, too low, 300 random lists), 2293 sprites shown and 1128 events, bit for
  bit; the self test breaks the gap, the event line, the stable sort and the pool order and sees all
  four. `mx_commit` costs at most 10 356 cycles for 24 entries (**py65, 1 MHz**), 3 061 for the
  craft alone. VICE `--fly --mux --view=d --cut=5`: a test scene of 15 pool sprites (`TEST_SCENE`,
  5 shapes, colours, the ninth bit of x, 4 sprites in one line, one beside the craft, some over the
  panel) with the craft and the exhaust: frames 1, 40, 90: 0 wrong pixels (the composition of the
  expected picture is `MX.draw_pool`). Without `--mux` the same frames: 0 wrong pixels.
- Ultimate 64-II (measured, `$D031` = `$8F`): the normal build in the same six positions as above:
  63.3, 63.4, 63.4 frames/s in the three worst, 67.8 median, 76.3 cheapest (63.7, 63.9, 63.7 /
  68.3 / 76.7 before), so the multiplexer costs about 0.6 %; 25.0 pictures a second synced.
  `lander_fly_mux.prg` (the same with the test scene: 23 sprites, 14 events a frame): 25.1 synced,
  74 to 76 pictures a second without sync. I did not look at it on the monitor.

## Lander: shots (`lander_fly.prg`)

The craft fires along its nose. Button: RETURN, or the fire button of a joystick in port 1 (fire in
port 2 is the hover engine). Spec `ref/lander_shots.py`, code `shots.asm` (bank 3, after the multiplexer).

- A shot is a world point: x, z in tiles 8.8, height in world units 8.8, speed = nose (x, z of the
  rotation's third column) >> 1 tiles / 256 a tick. 4 shots, 36 ticks of life, 8 ticks between two
  shots, born 8 world units below the craft's centre. It dies when its time is up or the ground
  (`ground_go`, the bilinear lookup of the craft's ground() entered at the tile) is as high as it.
- Its picture is a pool sprite (shape 5 of `lander_mux`): the point minus the camera >> 3 gives world
  distances, 1/z from the table, x = CX + relx * r >> 8, y = CY + (camera height - alt) * r >> 8,
  like the craft. `shots_view` runs once per picture at the end of the camera set-up, `shots_game`
  (from `mx_game`) adds the entries after the flip.
- Tests (**py65**): the shots are part of the state compared in every frame, and where each is seen
  on the screen (`sv_*` against `entry()`); the piece `shots` flies all headings, hills, the wrap of the
  map, 2 ticks a picture, a crash with shots in the air: 1676 shot-frames in view, 463 alive but out
  of view; 7 deliberately broken bytes (speed, ground test, life, pause, height, centre, depth) are all
  detected. The full run: 3083 frames exact, worst frame 1 027 221 cycles (py65, 1 MHz).
  A bug the comparison found: x = 80 + m overflowed 8 bits for m >= 176.
- VICE (`--fly --shots` and `--mux --shots`, with the new composition of every sprite by its hardware
  number in `lander_ship.screen_image`): frames 1, 40, 90: 0 wrong pixels (one shot in the first
  frames, up to 27 sprites with the test scene).
- Ultimate (measured, nobody pressed the button): the same six positions as before, 63.3 / 63.5 /
  63.5 frames/s worst, 67.8 median, 76.5 cheapest, so idle shots cost nothing measurable. The cost
  with shots in the air is not measured.
- Not done: objects do not stop shots.

### Shots behind hills and objects

- A shot is hidden by what is drawn nearer than it, as the craft is, but each shot has its own tile
  row. `lander_shots.view()` gives the pixel (x, y) and the tile row `(relz + (camz & 255) >> 3) >> 5`
  (0 = nearest, the number the tile loop counts down). `lander_ship.render_world(shots=...)` starts
  collecting the cover of each shot after the row it is in (and after the craft's shadow of that row):
  the 4 x 4 pixels the shot sits on (columns x - 2 .. x + 1, rows y - 2 .. y + 1), one bit each. The shape
  is cut (`cut_shape`): a cell of the shot's lines 0 to 5 (4 cells wide, window row `(line + 1) >> 1`)
  goes where its pixel is covered. Each of the 4 shots has its own block (ptr 29 .. 32) for this.
- 6502 (`shots.asm`): `shots_view` also keeps the pixel and the row of each shot in view;
  `shots_row` (from the tile loop, after each row) switches on a shot whose row has come;
  `shots_mark` (from `poly16.asm`, after each polygon filled) ORs what the polygon covers of the 4 x 4
  pixels into a nibble a row (`sk_cov`, the same layout as the craft's `cover`, so the craft's `ckeep`
  table cuts it); `shots_cut` (after `plume_draw`) writes byte 1 of the 6 lines of each shot's block
  in the back buffer (the shape is only 4 cells wide, so that is the whole of it). With no shot in
  view the cost is `lda sk_on` after each polygon and the check per tile row.
- Memory: the 4 blocks are 3 more shapes in each of the two banks (+192 bytes each). To make room
  the panel font moved to low memory (`panel.inc`, generated), the shots' variables as well
  (`shots_data.asm`), and `shots.asm` itself to `$bba0` (after the boot code, in bank 2, where the VIC
  does not look).
- Tests (**py65**): the state check now compares the tile row, the pixel and the whole 64 bytes of the
  block of every shot in view with the reference, in the existing pieces and in a new one (`shotcut`:
  four shots placed at random in front of the craft over hills, 160 pictures, 363 shots in view, 80 of
  them cut). Six more deliberately broken bytes (the tile row, the switch-on, the window rows, the
  columns, the rest mask and the line to window row table) are all detected; the first version of
  the test did not see a wrong window row until the random piece was added. A bug found: the
  reference started a shot's cover before the craft's shadow of the same row was drawn, the 6502 after.
  The reference now does it the way the 6502 does (it makes no visible difference).
- VICE (`--fly --shots`, frames 1, 2, 8: the shot loses 6, 2 and 6 cells to hills): 0 wrong pixels.
- Ultimate (measured, program started afresh before each run, nobody fired): 63.4 / 62.8 / 63.0 and
  63.2 / 63.4 / 63.4 worst (two runs), 67.9 and 67.5 median, 76.8 and 76.2 cheapest, so nothing
  measurable in idle. The cost with shots in the air is not measured on the machine; py65 at 1 MHz:
  the worst frame of the full run is 1 036 985 cycles (1 027 221 before the cut, but the flights differ too, so this is not
  a clean comparison). Full run OK: 3246 frames exact in 15 pieces, 2039 shot-frames in view, 147 of them cut by the land.

## Experiment: one sprite twice in a line? (`vice/xsplit.asm`, `vice/run_xsplit.py`)

Question: if X is rewritten in the middle of a raster line, can one hardware sprite show twice in
that line (it would give more sprites at the craft's height)? Test in VICE x64sc at 1 MHz (cycle
exact, **VICE, not the real chip**): one hires sprite on an empty screen, no badlines, in each of its
21 lines X1 is written at the start and X2 = X1 + 48 a fixed time later, the positions move across the
line from one sprite line to the next; delays of 10, 20 and 30 cycles. Result: in 0 of 58 lines two
complete images (13 pixels each) appear. With a delay of 20 cycles, in 5 lines the first image was
shown in full and X2 was written to a value ahead of the beam: no second image. An X change in the
middle of a picture does not move the rest of it (it keeps shifting out where it was). So the VIC-II
loads the line's three data bytes once and a second X match shows nothing: more sprites at the
craft's height can only come from the vertical multiplexer, not from horizontal timing. (When X is
written to a value behind the beam, VICE starts the sprite at once at the beam: not relied on,
not checked on the real chip.)

## Plan: a small space game, "Patrol" (draft, 13 Dec 2026)

Formerly `PLAN.md`, translated from Slovak. Never built past stage 1; the project turned to the
landscape game below.

Working title **Patrol** ("Hliadka"). An original game on our engine: you sit in a ship, turn in
space, a radar shows the surroundings, and you shoot attacking ships that come in waves. Goal:
50 FPS on the Ultimate 64 in turbo mode (a stock C64 would only run it slowly).

### Screen

The whole screen stays a **bitmap**; only the mode changes: a raster interrupt switches the
multicolour bit in `$D016`. Text and instruments are **hires** (320 px wide), the 3D view multicolour.

```
rows 0-1      SCORE 001250   COBRA3   DIST 0.8   FPS 50      hires, 2 x 40 characters
rows 2-18     ..........................................     multicolour, 160 x 68
                                 +                           sight in the middle
rows 19-24    speed ||||     ( radar )     energy ||||       hires, 6 rows
```

- **3D view:** 17 character rows, i.e. 160 x 68 logical pixels (then 160 x 100). The projection
  centre moves from y = 50 to y = 42.
- **Why not character mode:** it would need its own character set in both VIC banks and a second
  screen setup. A hires bitmap uses the same memory as now; one register changes. Text changes
  rarely, so the speed of characters is not needed.
- **Switching without flicker:** the last line of text (raster 66 on PAL) and the first line of
  the instruments (203) stay empty, black in both modes. On such a line it does not matter if the
  interrupt comes a little early or late, so no stable raster is needed. **In turbo mode this has
  to be checked on the real machine**; VICE has no Ultimate turbo.
- **Radar as in Elite:** an ellipse, each ship a dot with a vertical stalk (height above or below us).
- **Instruments and text** are drawn only when they change, but into both buffers. Clearing and
  filling the 3D part is limited to the view.
- **Colours:** in hires each 8 x 8 cell has two colours; two radar contacts in one cell fight over
  the colour. The 3D view keeps today's colours.

### Controls (joystick in port 2)

| input | action |
|---|---|
| left / right | roll |
| up / down | pitch |
| button | laser |
| `,` and `.` | slower, faster |
| RUN/STOP | pause |

SPACE toggles free running today; in the game it stays only as a debug switch.

### Key technical decision: turning the world

Today each ship has three angles and a matrix is built from them. For a player who rolls and
pitches, angles cannot be combined like that. Proposal:

- the world stands still; **the player has a position and an own orientation matrix**,
- each frame: a ship's position relative to the player = the player's transposed matrix x (ship - player),
- a ship's orientation on screen = player matrix x ship matrix (estimate about 3 000 cycles a ship),
- the player's matrix has to be re-orthogonalised now and then, or errors distort it.

Try this in the Python reference before the first instruction is written.

### Stages

Each stage: reference in Python first, then 6502, pixel test in py65, picture in VICE, and last a
test on the real machine.

| # | content | done when |
|---|---|---|
| 0 | finish the optimisations | tests pass, measured on the Ultimate |
| 1 | screen layout: 68-row view, hires text and instrument frame, raster split | ships are clipped to the view, nothing flickers on the machine |
| 2 | player camera and joystick; ships out of view not drawn, distant ones as a dot | you can turn round and find the ships |
| 3 | star dust | direction and speed of flight are visible |
| 4 | radar, speed, energy | the radar agrees with what is seen ahead |
| 5 | laser, hits, explosion | a ship can be shot down |
| 6 | enemy behaviour, waves, score, game over, title | can be lost and played again |
| 7 | sounds (SID) | laser, hit, explosion |
| 8 | tuning on the machine, NTSC | keeps the frame rate |

### State (end of 13 Dec 2026): stage 1 in progress

Done: the screen's reference `ref/game.py` (view, texts, instruments, sight), layout agreed.
`ref/scene.py` can draw into a window. No 6502 part yet.

Next steps (as planned then):

1. `game.asm`: `GAME = 1`, `VIEWER = 1` and `.include "ship.asm"`, so that the demos do not change
   (compare the `.prg` byte for byte). `run_test.build` must call `gen_ship` for it too.
2. `poly16.asm`: constants `VTOP`/`VBOT` (demos 0/100, game 8/76) in `clamp_row` and `edge16`;
   `SCR_CY` 42 for the game.
3. `hud.asm` at `$9000` (below `$4000` only about 1.4 KB is left): instruments and labels into both
   buffers at start, the target's name, FPS and the sight every frame.
4. Raster split: an interrupt on line 65 waits for 66 and switches multicolour on (`$D016` = `$18`),
   on line 202 waits for 203 and switches hires (`$08`); the frame counter stays on 251.
5. `gen_ship.py`: `hud.inc` (font, instruments), objects from `ref/game.py`, character numbers
   instead of offsets in the game's model records.
6. `run_game_test.py` (whole bitmap and colours, clipping top and bottom) and `vice/run_vice.py --game`.

### Budget

**Memory:** about 19 KB free (from the build after the optimisations). Below `$4000` only 1.4 KB
is left, so the game's code would go to `$9000-$BFFF` (12 KB). The `.prg` would grow to about
48 KB, or the code moves itself into place at start.

**Time (estimate):** a lower view saves part of the fill; camera, stars, radar and logic use it up
again. Planned for 6 ships at once at 50 FPS, 8 possible; to be checked after stage 2.

### Open questions (then)

- The Oolite ships are for non-commercial use only. For a freer game, own models are needed.
- How many kinds of enemies to start with? Proposed: three.

## Plan: the landscape game, "Lander" (draft, 14 Dec 2026)

Formerly `PLAN_LANDER.md`, translated from Slovak. This sprite based lander (root folder) led to
the game in `mega/`, which later replaced sprites and the bitmap with the beam-raced picture.

Working title **Lander**. Own design in the genre "a craft flies low over a landscape": own models,
colours, map and rules; from the classic games of the genre only the general technique is taken.
Goal: 50 FPS on the Ultimate 64 (64 MHz, PAL); a stock C64 would only run it slowly.

### State (14 Dec 2026)

Done and checked (py65 pixel for pixel, Ultimate 64-II):

- landscape of 12 x 12 tiles, camera with a fixed orientation (view "d", ~25 degrees below the
  horizon), one tile = one quad, non-monotone ones as two triangles,
- colours V2 (tile class in screen RAM: land, sea, pad),
- fog in the 2 back rows; the bottom 5 character rows are not drawn (room for a panel),
- map 64 x 64, repeating (torus), no edges,
- Ultimate: 50 FPS at 64 and 48 MHz; unsynchronised 97 to 112 FPS at 64 MHz (`$8F`) and 67 to 78
  FPS at 48 MHz with bad lines (`$0E`). So for the craft and objects about a quarter of a frame is
  left at 48 MHz, about half at 64 MHz.

Programs: `lander_v2_d_cut5.prg` (fixed path), `lander_joy.prg` (joystick). Details and numbers in
the Lander sections above (steps 1 to 3).

Stage 1 done (py65, VICE, Ultimate via the API); the real joystick still to try: up/down forwards
and backwards, left/right sideways, fire + up/down height. The worst frame is at low height
(765k cycles, estimated 81 % at 48 MHz and 61 % at 64 MHz), so at 48 MHz only about a fifth of a
frame is left for the craft.

Stage 2 done (py65, VICE, Ultimate via the API): an own craft ("beetle") drawn at run time into 4
multicolour sprites (2 x 2), a shadow in the bitmap, the camera follows the craft, the craft turns
into the direction of flight and tilts. Program `lander_craft.prg`. Sprites leave all colours to
the landscape; four sprites stay free for shots and enemies (and a multiplexer).

Stage 3 done (py65, VICE, Ultimate via the API): thrust on fire, gravity, drag, ceiling, landing
only on a pad (slow and nearly level), otherwise a crash and a restart on the pad. Program
`lander_fly.prg`. The camera does not go below height 140; near the ground the craft moves down
the screen to its shadow. Flight constants in `ref/lander_fly.py`.

Stage 4 done (py65, VICE, Ultimate via the API): the panel in the cut rows, straight in the bitmap
(fuel as a bar, height above ground, horizontal and vertical speed, score); fuel burns with thrust
and refills on a pad; the score is given for landing after a flight at least 30 units high. No
raster split needed. Spec `ref/lander_panel.py`, code `panel.asm`. Later: hovering burns 20 units
a frame of 20480 (about 20 s), side thrust a quarter, and exhaust dots fly behind the craft
(sprites 4 to 7, `ref/lander_plume.py`, `plume.asm`).

Stage 5 done in py65 and VICE: box, pyramid, tower, tree and tall tower (double, on low terrain) on
flat tiles, 179 objects on the map, drawn right after their tile (`ref/lander_objects.py`,
`objects.asm`). Objects use two global colours (black and light green, 5 tones), so they do not
change cell colours and cause no colour clashes with the landscape at their edges. Cost at 1 MHz:
box about 16 000, pyramid 15 000, tower 20 000, tree 11 000 cycles; worst frame 864 822 cycles.
Hitting an object is a collision (the floor over its footprint is its top, never a landing). The
craft hides behind nearer objects (software mask: sprite pixels are cleared wherever something
nearer was drawn after the craft's shadow; `cover` in `craft.asm`), costing about 0.6 % of a frame
(Ultimate, measured); the exhaust is masked too. A sprite multiplexer (`mux.asm`,
`ref/lander_mux.py`) gives shots and enemies whichever sprites are free (the craft and exhaust have
fixed ones, 6 sprites chained over two frames, so 2 are always free); about 0.6 % of a frame
(Ultimate, measured), checked by VICE with 15 sprites. Shots (`ref/lander_shots.py`, `shots.asm`):
RETURN or fire of the joystick in port 1, 4 shots, they die by time or by the ground; hills and
objects nearer than a shot hide it (each shot has its own sprite block, clipped after the landscape
is drawn); py65 and VICE agree. Left: cheaper drawing, enemies.

### Key decision: the camera does not turn

The camera keeps a fixed orientation and only follows the craft (x, z, possibly height). Only the
craft turns. That keeps the landscape's projection cheap (1/z once a row). Turning the whole
landscape would mean 1/z for every corner and a different drawing order; not for now.

### Stages

Each stage: reference in Python first, then 6502, pixel test in py65, VICE, and last a test on the machine.

| # | content | done when |
|---|---|---|
| 1 | camera follows a point instead of a fixed path; smooth movement in all directions (also backwards and sideways), camera height | the map can be "flown" with the joystick without a craft |
| 2 | craft: own model, turning (heading and tilt), drawn into the landscape at the right place in the row order, shadow on the ground | the craft is visible and does not break the order with the landscape |
| 3 | physics: thrust, gravity, inertia; ground height under the craft, landing on a pad, crash | take off, fly over, land |
| 4 | panel in the cut bottom: fuel, height, speed, score (hires or cell colours) | the numbers agree with the flight |
| 5 | objects on the ground (box, pyramid, tower, tree) drawn with the row they stand in | they do not show through hills (done, py65 and VICE) |
| 6 | shots, particles, enemies, mission goals | playable |
| 7 | sounds (SID) | engine, shot, explosion |
| 8 | a larger world: map in the REU or heights computed on the fly; NTSC; tuning on the machine | the world does not repeat every 64 tiles |

### Speed (what can still be gained)

By the profile, time goes mainly to the per-polygon overhead (edges, division, row setup), not to
writing bytes. Next steps if room is needed for the craft and objects:

1. Compute each edge shared by neighbouring tiles once (today it is divided and walked twice).
2. Cheaper setup of short rows (1 to 2 bytes).
3. Clear only what the new frame does not cover (today ~6 % of the time).

### Final recommendation: 25 pictures/s (PAL) and 30 pictures/s (NTSC)

If time runs short at the end (above all at 48 MHz or with more objects), the cheapest speed-up is
to render only every second vblank. Not done; a recommendation:

- **Why not 24:** 24 does not divide 50 or 60; every few frames one would be doubled and judder.
  Every second vblank gives 25 (PAL and SECAM, 50 Hz) and 30 (NTSC, 60 Hz), both smooth.
- **Time:** the frame budget doubles. The worst frame is 790 011 cycles (py65, 1 MHz, without bad
  lines), estimated 42 % of a frame at 25 Hz on 48 MHz (today 84 % at 50 Hz).
- **Physics in real time:** gravity, thrust, drag, fuel use and exhaust particles are per frame
  today. At 25 Hz everything would slow to half and NTSC would differ from PAL, so the constants
  must be recomputed per time step (1/25 s and 1/30 s): the reference (`ref/lander_fly.py`,
  `ref/lander_plume.py`) and the tests parameterised by the TV standard.
- **Where:** `wait_flip` waits for two vblanks instead of one (`vbl` already counts the IRQ on line
  251); the start screen already knows the standard (`b_pal`).
- **Unverified:** how it looks and handles at 25 Hz on the machine.

### Open questions (then)

- Controls: joystick (turning + thrust), or a mouse as in some games of the genre?
- Panel: hires text through a raster split (as in the "Patrol" plan), or only cell colours?
- Check on the machine whether fog and the cut are enough against popping at the sides; if not,
  add columns at the back or a frame.

## Notes

- Stage A was rewritten from the description in `CLAUDE.md` of that time; the original sources
  were not on this computer, so the older figures given there (139k / 153k) do not apply.
- A single convex cube needs no depth sorting; back face culling is enough. Sorting
  comes with more objects (step C).
- Edge slopes still use shift and subtract division; the reciprocal table is used
  for the perspective only.
