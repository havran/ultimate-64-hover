# c64hover: a 3D landing game for the Commodore 64 Ultimate

## What this is
A landing game over a filled, 16-colour 3D landscape (inspired by Lander/Zarch/Virus, not a port),
written in **6502 assembly** for the **Commodore 64 Ultimate / Ultimate 64 Elite II with 64 MHz
turbo and an REU**. One PRG for PAL and NTSC. It does not run on a stock C64 or in VICE.
The game lives in `mega/`; the root folder holds earlier stages (cube, ships, sprite lander), see
`docs/HISTORY.md`. Repository: github.com/havran/ultimate-64-hover, **public, MIT**
(`models/oolite/` is CC BY-NC-SA 3.0). Branch `megacolour`, `main` is fast-forwarded to it.

## Working rules
- Reply to the user in **Slovak**. Code, comments, commit messages and docs in **English**.
  Be concise and say plainly what is verified and what is assumed.
- Label every number and claim: **measured (py65 / ue2emu / VICE / real Ultimate)** or **estimate**.
  Do not claim hardware behaviour you did not measure. Do not pretend something ran.
- Keep this project in its own repo. Never put C64 code into an unrelated repository.
- Commit, push, release or upload a GitHub release only when the user asks. The repo is public:
  check what goes into a push (no secrets, no private data).
- Exception the user asked for: once a visual change builds, **upload it to the real Ultimate at
  once** (`python mega/upload.py`), say it is not tested yet, and run the tests in the background.
  The user looks at the picture and reports.
- Changing the real Ultimate's settings needs the user's permission.
- Long jobs (tests, the demo planner, the emulator) run in the background. Do not poll them with
  short `sleep` loops: it costs tokens. Wait once, for about the expected time.
- Secrets: the Ultimate's network password is `ULTIMATE_PASSWORD` in the environment or in
  `E:\Retro Gaming\_commodore64_\_ultimate_64_development_\.env`. Scripts read it via
  `mega/run.py` and never print it. Never commit `.env`. Never pass the user's email to outside services.

## Platform facts (what the code relies on)
- CPU 6502 (6510) at 64 MHz turbo: `$D031 = $8F` ("Turbo Control" = "U64 Turbo Registers").
  After `run_prg` the machine stays at 1 MHz for about 3 s: wait 4 s before timing anything.
- **Bad lines stall the CPU even in turbo** (measured, real Ultimate). The beam-raced picture
  rewrites `$D011` YSCROLL every line so no bad line happens.
- REU DMA with turbo: about 0.23 us a byte, about 8 us to set up one transfer (measured, real Ultimate).
- After `$dc00` bits 7-6 change (any keyboard scan) the POT registers `$d419`/`$d41a` read 0 for up to
  10 raster lines, then the true value (measured, real Ultimate): `start_up` and `buttons` leave port A at `$bf`.
- REST reads/writes of memory (`machine:readmem`) stop the CPU: the picture flickers or shifts.
  Do not poll memory while the user looks at the picture.
- The REST video stream call fails on fw 3.15a ("Network Host Resolve Error"). The user sees the
  picture in their C64U Slim-Viewer or on the monitor and sends screenshots (3x scale, PAL frame 384x272).
- PAL: 312 lines x 63 cycles, world 50 ticks/s, 25 pictures/s (2 ticks a picture).
  NTSC: 263 x 65; ticks per picture vary, everything is indexed by ticks.
- Real machine: Ultimate 64-II, firmware 3.15a, IP 192.168.1.228 (user's LAN; a cloud sandbox cannot reach it).

## How the game works (mega/land.asm)
- **Picture**: 320 x 132, any of 16 colours per pixel, no bitmap mode and no sprites: the CPU
  writes `$D021` in step with the raster beam, a row per raster line. One text row above and two below the
  picture (score row; FUEL gauge; ALT, HSP, VSP; picture lines 62-193, lower rows from line 195) are ordinary VIC text with the game's own 43 characters (hires; the gauge's 5 are multicolour, `$D016 = $D8`, `$D022` dark grey).
- **Rendering** between two displays, one buffer: phase 1 transforms and walks polygon edges into
  per-row span lists (no visible byte changes); phase 2, right after a display, clears the last
  picture's spans and fills the new ones. Flat shading with checkerboard half steps, painter's
  algorithm, back faces culled.
- **World**: 512 x 512 tiles (positions wrap). Coarse 128 x 128 height map in the REU; the 12 x 12
  tile window in view is made while flying (bilinear + noise, flat pads). Trees, houses, towers,
  rocks and saucers come from a hash of each 4 x 4 block, not from stored data. Nine 3 x 3 pads.
- **Craft**: polygon model in the same picture, exhaust particles, physics at 50 steps/s. Joystick
  turns/tilts (or W A S D), fire or `=` = engine, a second button (POT X or POT Y of port 2 below 128) or RETURN = guns; port A rests at `$bf` so that the SID reads port 2's POTs, and `pots` reads them once a picture, before the keyboard. Saucers: 3 sizes, 3 hits, points small 300 / medium
  200 / big 100. Score 16-bit, 5 digits. The HUD redraws only when `m_dirty` is set.
- **Demo**: F1 on the start screen, or 10 s without a key there. A tape of (stick bits, tick count) pairs (`mega/demo.tape`,
  made by `mega/demo_pilot.py` on the reference) is copied to REU bank 2 at start; `demo_in`
  replays it: two pads, 82 s. Its end, the button, `=` or SPACE restarts (below).
- **Restart**: `init` copies the program as loaded ($0801 to `image_end`) to REU bank 2 at `$2000`.
  RUN/STOP + RESTORE (`nmi_stop`) or ending the demo calls `restart`: the image back by DMA, `WARM = 1`,
  the start screen shows its list at once.
- **End of a game** (`game_over` in land.asm): by the same restart, `WARM = 2` after the ninth pad: the victory
  scene, the high scores, the start screen; `WARM = 3` after the last craft: without the scene. The points
  wait in page 2 (`FSCORE`, the bursts' variables). The TEST build starts a new game at once, as the reference does.
- **Victory scene** (`victory.asm`, spec `ref_victory.py`): a program of its own, the craft (219 points, 101 faces) on
  the whole screen, borders included: DEN = 0, the CPU writes `$d020`, 384 x 128 pixels two lines high, buffers at
  `$1000` and `$7000`; 18.4 pictures/s (measured, real Ultimate, PAL). Packed in the PRG (`pack.py`, `unpack.asm`),
  unpacked over the game at `$0801`; SPACE or fire jumps to `$0100`, where `scene_go` left the code that brings the game back.
- **High scores** (`hiscore.asm`): 8 entries, three letters by the stick or the keys, F3 on the start screen. Only in
  the REU (bank 2, `$1F00`, with a check sum): gone when the machine is switched off.
- **Saucers climb and sink** (`saucer_hover`, `sc_hover`): from one noise value to the next along a sine, 256 / (5 - size)
  ticks each, the lower and the upper half of the range in turn, by the 16-bit tick count `spin` / `spinh` (`$02FF`) and the hash; nothing is stored. `spin` starts at 0 with the
  program, so the demo's tape meets them where the planner did: plan it anew after any change of this.
- **Bursts** (saucer shot down: `ex_t/ex_bx/ex_bz`; crashed craft: by `f_timer`): 24 ticks, an
  implosion (8 ticks, points halved every two) then 16 sparks (`bline` from guns.asm, lines 2 px thick).
- **Start screen** (`start.asm`): detects PAL/NTSC, Ultimate, turbo and REU, shows a checklist,
  waits for SPACE or fire (or F1: the demo; it starts by itself after 10 s without a key).

## Memory map (land.prg)
| address | what |
|---|---|
| `$02-$FF` | zero page variables |
| `$0100-$01D5` | stack page: resident code `lowcode.asm` (demo_in, sc_hurt, hnum), copied at start; the stack has `$01D6-$01FF` (deepest seen: 14 B, test_land asserts 16 B of room) |
| `$0200` | row span counts; `$02A0` world STAGE; `$02C0` saucers; `$02F3` demo variables, `$02F8` WARM, `$02F9` the burst's |
| `$0300` | `scrylo` / LINEB; `$03C9-$03FF` code copied by `low_init` (habs, altcol; full) |
| `$0400-$047F` | text screen (3 rows); `$0480-$07FF` tables (copied from `low_load`) |
| `$0801-$3B98` | BASIC stub `SYS2061`, code and tables (region 1) |
| `$3EA8-$3FFF` | HUD character set, 43 characters (VIC bank 0, `$D018 = $1E`); `HUD_CHARS` moves the start |
| `$4000-$CFFF` | picture buffer, a page a row: 160 bytes of pixels (2 a byte), then span records. Rows 0-11 (`$4000-$4BFF`) are never shown: code region 2 (up to `prog_end`). At load time the rest holds one-time data that `start_up` copies away before the first clear: tables, drawing code, start screen and high scores up to `$8C00` (the world is unpacked over them to `$4C00-$8BFF`, then goes to the REU), behind it the start-up code, the packed world, low code, demo tape, the packed scene (to `$C3E1`) |
| `$D000-$DFFF` | I/O; RAM under it (`$01 = $34` while drawing): `$D000` heights of the 16 x 16 tile window, `$D100` its pad flags, `$D200` exhaust, `$D278` drawing code |
| `$E000` | slope table; `$F000-$FAFF` multiply and 1/z tables (last pages: span patterns) |
| `$FD00-$FF5F` | per-row extents (oldmin, oldmax, innl, innr); `$FF60-$FFF9` rectangles |
| REU | bank 0 coarse heights, bank 1 radar rows, bank 2 demo tape (offset 0), high scores (`$1F00`) and the program's image (`$2000`) |

Free memory: the load image has about 5 KB below `$8C00` and 3 KB up to `$CFFF`, region 1 has 624 B (`region1_end` to the character set), region 2 33 B, the
drawing under the I/O ~8 B, engine.asm's holes (sections `sc_hole_a` .. `d`) a few. The start-up
code (`cold_start` on) lies in the picture's memory, not in region 1 (check
`.cerror` messages and `mega/land.lbl`). The stack page and page 3 hold code copied by `start_up`.
Copy loops for blocks over 128 bytes must count up (`bpl` fails past 128).

## Workflow: reference first
1. **Python reference is the spec** (`mega/ref_land.py`, `mega/mission.py`, `mega/world.py`):
   integer math, the same algorithm as the 6502. Change it first.
2. **Generate and assemble**:
   `python mega/gen_land.py` then
   `tools/64tass/64tass.exe -a -q mega/land.asm -o mega/land.prg -l mega/land.lbl`
   (`-l` labels, `-D TEST=1` the harness build). Check the exit code and `.cerror` messages.
3. **py65 tests** compare the 6502 with the reference exactly (picture bytes, text pixels, game
   state, SID registers, cycles):
   `python mega/test_over.py` (the end of a game) and `python mega/test_victory.py` (the scene; each under a minute),
   `python mega/test_land.py --quick` (~9 min), full run without `--quick` (long; run it from a
   copy of the tree, it reassembles sources while running), `--ntsc`, `python mega/test_start.py`.
   A feature is not done until these pass. py65 is in `tools/py65` (works from this tree).
4. **ue2emu** (emulator of the Ultimate 64-II with real firmware, on the user's PC) for the whole
   program with REST, turbo, REU. Results are **measured (ue2emu)**, not hardware.
5. **Real Ultimate**: upload, the user watches and reports.

## Commands
- Upload and run on the real Ultimate: `python mega/upload.py [prg]` (FTP to
  `/USB1/_ultimate_64_games_/c64hover.prg`, read back, `runners:run_prg?file=`).
- `python mega/run.py land` / `land go` (build, POST to `runners:run_prg`, past the start screen,
  measure rates; this polls memory, so not while the user watches); `run.py joy up fire` holds inputs.
- REST API: `http://<ip>/v1/...` with header `X-Password`; check the firmware's docs before using a
  new call: https://1541u-documentation.readthedocs.io/en/latest/api/api_calls.html
- Demo tape: `python mega/demo_pilot.py` (writes `mega/demo.tape`; 13-25 min for nine pads, two not timed; `--cut` shortens the tape there is; the tape must fit
  below `$D000` in the PRG, ~6 KB).
- ue2emu: read `E:\Retro Gaming\_commodore64_\_emulators_\ue2emu-0.8.0-windows-x86_64\AI_OVLADANIE.md`
  (Slovak). Own headless instance, from that folder, with a **copy** of the flash file:
  `ue2emu.exe run --firmware firmware\update.ue2 --flash flash_claude.bin --roms firmware\roms --net user --hostfwd tcp:8091:80 --control 127.0.0.1:6411 --headless`.
  REST then on `127.0.0.1:8091` after ~20 s of boot; it runs ~2.5x slower than real time.
  An already running ue2emu belongs to the user: do not close it, stop only your own by process id,
  never share its `flash.bin`, keep ports on 127.0.0.1. Delete your flash copy afterwards.
- Windows: the Bash tool is Git Bash; write long scripts to files instead of heredocs. PIL and
  numpy are not installed (decode PNGs with zlib).

## Tools and references
- **64tass** (`tools/64tass/64tass.exe`), **py65** (`tools/py65`), Python 3.
- **X64 IDE** (https://x64ide.com/, installed by the user): edits the HUD characters.
  `python mega/gen_ide.py` writes `art/hud.web64proj` (kept if it exists, `--force` overwrites);
  after the user redraws and saves, `python mega/ide_import.py` takes the shapes to
  `mega/chars_edit.json`, which `mission.py` reads. Its MCP/automation is not verified: use the project file.
- **VICE** (`x64sc`) only for the earlier stages (no turbo, no Ultimate REU timing). Never run it without `-limitcycles`.
- References: Ultimate docs (link above), VIC-II timing (Christian Bauer's "The MOS 6567/6569
  video controller"), 6502 instruction set and C64 memory map (e.g. `sunsided/6502-skills`).

## Plan
`PLAN.md`: steps done, steps asked for next, ideas not decided. Keep it current when a step is done.

## Layout (mega/)
```
ref_land.py, mission.py, world.py, objects.py, sound.py   reference (spec)
gen_land.py        writes the .inc files (fonts, tables, demo tape) from the reference
land.asm           the game; includes engine, world, flight, tri, draw, guns, shots, saucers,
                   saucer_hit, plume, mission, sound, start, lowcode
test_land.py       py65 tests against the reference; test_start.py the start screen
victory.asm        the victory scene, a program of its own; ref_victory.py its spec, gen_victory.py its tables,
                   test_victory.py; pack.py and unpack.asm the packer (world.pack, victory.pack)
hiscore.asm        the high scores; test_over.py the end of a game, won and lost
demo_pilot.py      autopilot that makes demo.tape; test_demo.py flies the whole tape on the 6502 code (~5 min)
joytest.asm        standalone test of both joystick ports (arrows, three buttons, POT values)
run.py, upload.py  the real Ultimate (REST, FTP); capture.py (video stream, not working on 3.15a)
gen_ide.py, ide_import.py   X64 IDE character project
```
