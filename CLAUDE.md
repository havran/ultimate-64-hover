# C64 polygon demo (Commodore 64 Ultimate)

## Goal
Smooth filled-polygon 3D (flat shaded, dithered) on a Commodore 64 Ultimate, **one render per frame at 50 Hz (PAL) or 60 Hz (NTSC)**, using FPGA turbo (up to ~48x; some boards 64x) for the CPU budget. If a frame is not finished in time the picture drops to 25/30 Hz, so the frame budget is the primary design constraint.

Reply to the user in **Slovak**. Code, comments and commit messages in English. Be concise and say plainly what is verified and what is assumed.

## Hard rules
- Keep this project in its own directory/repo. Never put C64 code into an unrelated repository (the cloud session may be attached to e.g. a Drupal repo).
- Never push, open PRs or install things outside the sandbox without being asked.
- Do not claim hardware behaviour you did not measure. Label every number as **measured (py65 / VICE / real Ultimate)** or **estimate**.
- The cloud sandbox cannot reach the user's LAN (e.g. the Ultimate at 192.168.x.x). Running on the real machine needs the user's computer (attach a folder via the computer tools) or the user runs the command themselves. Do not pretend it ran.

## Toolchain (all installable with `apt-get install -y 64tass vice`; Python: `pip install py65`)
- Assembler: `64tass -a -q main.asm -o main.prg -l main.lbl`  (`-l` = label file, `-L` is only a listing; `-D TEST=1` builds the harness variant).
- Emulator: `x64sc` (VICE 3.7). Ubuntu's package ships **no ROMs**. Use stub ROMs: 8 KB kernal whose reset/IRQ/NMI vectors point to `JMP $E000` at `$E000`, 8 KB basic and 4 KB chargen of zeros. Run headless:
  `xvfb-run -a -s "-screen 0 800x600x24" x64sc -kernal kernal.rom -basic basic.rom -chargen chargen.rom -drive8type 0 +sound -moncommands mon.txt -limitcycles 3000000 -exitscreenshot shot.png`
  with `mon.txt` = `load "main.prg" 0 0801` / `g 080d`. (`-sound 0` breaks option parsing; use `+sound`.) Screen shots are for **you** to look at; open them with the image Read tool.
  The stub KERNAL does not set the CPU port direction `$00 = $2f`, so a write to `$01` does not bank and `$A000`/`$E000` reads stay ROM: set `$00` in the program (as `lander.asm` does). `-exitscreenshot` shows the last finished video frame, often the buffer before the flip: stop with `break <halt>`, `ignore 1 20000`, `g`, then the monitor command `screenshot "x.png" 2` and `quit` (see `vice/run_lander_vice.py`).
- Cycle-exact logic tests: `py65` (`MPU`, `mpu.processorCycles`). It runs the same PRG as the real thing (TEST build skips VIC setup and raster waits), so correctness and cycles are testable without VICE.
- Do not run `x64sc` without `-limitcycles` or a timeout.

## Workflow (reference first)
1. **Python reference** (`ref/raster.py`) is the spec: integer-only math, same algorithm the 6502 will use (quarter-square multiply, truncating slopes, ordered dither). Tune the look and the algorithm here.
2. **6502 implementation** must match the reference **pixel for pixel** for every test frame (`run_test.py` decodes the bitmap and compares; it prints cycles per frame). A new feature is not done until this passes. Check that the test is not vacuous.
3. **Profile** by routine (py65 step loop grouped by label ranges) before optimising. Last profile: row fill 39 %, bitmap clear 30 %, edges 15 %, masked stores 10 %.
4. **VICE screenshot** to confirm real VIC-II setup (banks, multicolor, flip).
5. **Real Ultimate** only after 1-4. Report anything not run on hardware as unverified.

## Current design (stage A, done)
- Multicolor bitmap, 160x100 logical pixels; each logical row = 2 raster lines, so pixels are square. 4 colors **fixed for the whole screen**: `$D021` background + screen RAM `$BF` (01 = dark grey, 10 = light grey) + color RAM 1 (11 = white). A cell holds max 4 colors, so shading is 3 greys + dither (2x2 Bayer, 12 levels).
- Double buffering by switching the **VIC bank** (only the bitmap differs, screen/color RAM stay constant; color RAM `$D800` cannot be double buffered, so never vary it per frame):
  buffer A = bank 1: screen `$4000`, bitmap `$6000`; buffer B = bank 3: screen `$C000`, bitmap `$E000`. `$D018 = $08`, flip with `$DD00` bits 0-1 (`%10` bank 1, `%00` bank 3).
  Do **not** put a bitmap in bank 0 or 2 at offset `$1000-$1FFF` (the VIC sees the character ROM there).
- `$01 = $35` (all RAM except I/O). Code at `$0801` with BASIC stub `10 SYS2061`, `start = $080D`. The PRG must have the stub so "Run PRG" on the Ultimate works.
- Pipeline: clear back buffer, draw polygons (painter's algorithm, far to near, back faces culled), wait for raster line 251, flip. Edges: 16/8-bit shift-subtract division for the slope, 8.8 x accumulator, per-row `left/right` arrays, span fill with 4-pixel masked edge bytes.
- Measured with py65 at 1 MHz: avg 139k, max 153k cycles per frame (cube). Budget per frame at 1 MHz: PAL ~19.7k, NTSC ~17.1k cycles, so ~8x (PAL) / ~9x (NTSC) turbo is the minimum; 48x would be ~16 % load. Not yet measured with VIC badline effects or real turbo.

## Hardware notes to respect
- Turbo (CPU speed menu on the Ultimate, or its registers) breaks **stable raster IRQ** code and some fast loaders. Polygon rendering does not need stable raster; use a plain raster poll or IRQ only to flip buffers.
- Flip only below the visible area (line >= 251) to avoid tearing; if rendering overruns, the wait naturally skips to the next frame (25/30 Hz). Add a border-color timing bar (`$D020`) at render start/end to see the budget on real hardware.
- Make animation speed depend on frame counter, not on time, and parameterise PAL/NTSC (frame budget constant only).
- A program tuned for turbo will not run at full rate on a stock C64. Decide per target and say so.
- Colors: 16 fixed VIC-II colors; palette variants on the Ultimate change hue, not the count. More colors on screen means per-cell color RAM/screen RAM work (FLI/IFLI), which costs time and is not turbo friendly. Do that only after the polygon core is solid.

## Running on a real Ultimate (needs the user's network)
- The Ultimate has a REST API (`/v1/...`, e.g. `runners:run_prg`) and FTP. **Check the docs for the user's firmware before using a command**; send the PRG with the documented upload method, e.g. `curl -X POST --data-binary @cube.prg http://<ip>/v1/runners:run_prg`. If the machine is not reachable from the sandbox, give the user the exact command to run themselves and ask for the observed result (fps feel, border timing bars, artefacts).

## Roadmap
- A. Done: reference + 6502 fill + double buffer + VICE check. (Last py65 + VICE re-run after adding the SYS stub was interrupted, so re-run both first.)
- B. Rotation + perspective in 6502 (8.8 fixed point, quarter-square table, sine table, reciprocal table instead of division). Match the reference pixel for pixel.
- C. Clipping, more objects/polygons, larger scenes; measure polygons per frame against the budget.
- D. Cheaper clear (erase only used rows / bounding box), inline `putm`, reciprocal slopes. Optimise only what the profile shows.
- E. Color: per-object color via screen RAM per cell (double buffered screen RAM), then FLI/IFLI experiments.
- F. Real-hardware tuning with the user.

## Optional helpers (verify they are maintained before relying on them)
- MCP: `cliffhall/mcp-c64` (64tass build + run), `simen/vice-mcp` or `barryw/vice-mcp` (VICE debugging), `c64bridge` (real Ultimate via REST), TRX64/C64RE (cycle-accurate emulator with JSON-RPC, reverse-engineering oriented).
- Skills: `sunsided/6502-skills` (instruction set, memory maps, C64 I/O reference).

## Layout
```
ref/raster.py   reference rasterizer and polygon export
gen_data.py     writes data.inc (frames, dither patterns, row tables)
main.asm        6502 program (TEST=1 for the harness)
run_test.py     py65: pixel compare + cycles per frame
vice/           stub ROMs, mon.txt, screenshots
```
