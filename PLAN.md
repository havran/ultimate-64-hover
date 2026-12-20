# Plan (updated 18 Dec 2026)

The game in `mega/` (see `README.md`, technical details in `CLAUDE.md`). Earlier plans and stages:
`docs/HISTORY.md`. Every step: reference in Python first, then 6502, py65 tests equal to the
reference, then ue2emu and the real Ultimate.

## Done

| # | step | checked |
|---|---|---|
| 1 | Beam-raced picture: 16 colours on every pixel by writing `$D021` in step with the beam, no bad lines | py65, real Ultimate (viewer screenshot, pixel for pixel) |
| 2 | Landscape at 25 pictures a second (PAL) / 30 (NTSC), two-phase rendering, one buffer | py65, real Ultimate |
| 3 | Flight: thrust, gravity, drag, landing, crash; exhaust particles | py65, real Ultimate |
| 4 | World 512 x 512 tiles from a coarse map in the REU; radar; nine pads | py65, real Ultimate |
| 5 | Trees, houses, towers, rocks in three sizes, with collisions | py65, real Ultimate |
| 6 | Game: visit all nine pads, lives, score, fuel, win and game over; SID sound | py65, real Ultimate |
| 7 | HUD as VIC text in own hires characters (editable in X64 IDE) | py65, real Ultimate |
| 8 | Guns on the wings (E key), fire is the engine | py65, real Ultimate |
| 9 | Start screen: PAL/NTSC, Ultimate, turbo and REU check; one PRG for both standards | py65, real Ultimate |
| 10 | Saucers: three sizes, spinning, solid, shot down by 3 hits; explosion on a crash | py65, real Ultimate |
| 11 | Points 300 / 200 / 100 (small / medium / big saucer), 5-digit score | py65, real Ultimate |
| 12 | Demo (D on the start screen): autopilot tape in the REU, shoots saucers, lands on all pads | py65, ue2emu, real Ultimate |
| 13 | HUD rework: one text row over the picture (lives, `PLATFORMS`, `SCORE`), two under it (`FUEL` and a 35-cell gauge to the right edge; `ALT` green / yellow / red towards 0, `HSP`, `VSP`); 10 new letters (42 characters), picture rows 62-193 | py65 (quick, PAL + NTSC); the real Ultimate: uploaded, the user has not confirmed yet |
| 14 | The pad number painted in the middle of the pad (24 x 65 units, 36 from the left edge, 15 from the near and far edge); a craft standing on the pad hides most of it, in the air it is whole | py65 (quick, PAL), ue2emu (start of a game, PAL); the real Ultimate: uploaded, the user has not confirmed yet |
| 15 | Fuel gauge: the unlit part of the last lit cell is dark grey (the text is in multicolour: `$D016 = $D8`, `$D022` dark grey, the gauge's cells in colour RAM 8 and up; the craft icons' right halves are cyan: a hires character cannot be grey in multicolour, and light blue, 14, is multicolour too) | py65 (quick); the real Ultimate: looks right (the user) |
| 16 | The demo plays over and over; only the joystick's button, `=` or SPACE ends it (a new game of the player's own); it starts on F1 or by itself after 10 s without a key on the start screen | py65 (quick), the real Ultimate: not looked at yet |
| 17 | Keyboard controls: W A S D move, `=` the engine, RETURN the guns (the E key no longer does anything); the stick works as before, both together | py65 (quick: every stick, button and key combination), the real Ultimate: not looked at yet |
| 19 | Free memory: the row setup between two picture lines was in `engine.asm` twice (`setrow` and a copy inline after `line_end`); now one `jsr setrow`, `line_wait` 12 cycles shorter. Region 1: 610 bytes free (was 13) | py65 (quick, PAL), the real Ultimate: picture fine in PAL and NTSC (user) |
| 20 | Back to the start screen: Run/Stop + Restore (any time) and ending the demo (button, `=`, SPACE) restart the program from the copy of its image that `init` puts in REU bank 2 (offset `$2000`) before anything changes; the start screen then shows its list at once. The NMI handler and `restart` are about 60 bytes of region 1 | py65 (quick, PAL: RESTORE alone does nothing, with RUN/STOP it restarts; the demo's end restarts; the image equals the PRG), `test_start.py`; the real Ultimate: the build runs (user), Restore not reported separately |
| 18 | Bigger explosion: a saucer shot down and a crashed craft implode (pulled to their middle, halved every two ticks; the saucer white with no shadow), then sixteen sparks fly out (lines two pixels thick, white, yellow, orange, red; a saucer's times its size, across the view at its depth; 24 ticks in all). Room: `sd_idx` moved out from under the I/O, spark helpers in `engine.asm`'s hole d; region 1 has 13 bytes left | py65 (poses with every age of a burst, saucers shot and solid; quick), the reference over the whole map (every spark within the 6502's bytes); the real Ultimate: looks right (user) |
| 21 | A second fire button shoots the guns: POT X or POT Y of port 2 below 128 (`$d419`, `$d41a`), RETURN as before. `mega/joytest.asm` shows both ports live | py65 (quick, PAL and NTSC: every stick state, both buttons, every key combination); the real Ultimate: the first version (`61fc5d3`, `cdda5d8`) shot all the time, for the POT registers read 0 for up to 10 raster lines after the keyboard is read; now read once a picture before that. The start screen left port A at a keyboard column, so one volley flew at the start: `start_up` puts it at rest. Released reads `$ff` and no shot flies in three starts of three (measured); shooting with the button OK (user) |
| 22 | Free memory: the row setup between two picture lines as two loops (680 bytes unrolled, now about 130; 215 cycles longer, taken from the wait at the line's end), the start-up code out of the resident region, the rotation's table patches as a loop, two routines into the alignment holes. Region 1: 776 bytes free (was 6), region 2: 33 (was 0) | py65 (quick, PAL and NTSC; every row of the picture starts on its cycle); the real Ultimate: picture OK (user), Restore not reported |
| 23 | The joystick's fire starts the game from the start screen, as SPACE does (it waits until the button is up again) | py65 (`test_start.py`), the real Ultimate (user) |
| 24 | The demo lands on two pads (59 s, was nine in 333 s), then the start screen comes back and starts it again after 10 s without a key; the tape is 1 KB (was 5.4) | py65 (quick, PAL and NTSC), the real Ultimate (user; one round read over the network: starts by itself, two pads, start screen, again) |
| 25 | The victory scene after the ninth pad: the craft, large and in detail (219 points, 101 faces), turns over moving stars on the whole screen, borders included (384 x 128 pixels, 16 colours), until SPACE or fire. The world's heights are packed now (16 KB as 4), which made room for the scene (14 KB as 7) | py65 (`test_victory.py`: 48 pictures exact, every pixel on its cycle in PAL and NTSC; `test_over.py`: the way there and back); the real Ultimate, PAL: the picture on its own OK (user), 18.4 pictures/s; from the game 18.9 (both measured), NTSC works very well (user) |
| 26 | High scores: eight places, three letters by the stick or the keys, after a game won or lost (a lost game goes back to the start screen) and by F3 on the start screen; kept in the REU | py65 (`test_over.py`); the real Ultimate: in use in NTSC (user) |
| 27 | Saucers climb and sink at random, each in its own rhythm, the heights by turns in the lower and the upper half of their range (the first version idled now and then: user): 28 to 109 units over the ground (small; medium 36 to 105, big 49 to 104), 31 units a second on average, 95 at most (medium 20 and 65, big 11 and 35; computed on the reference). Shots and crashes follow. The small one over pad 6 has to be shot down or timed: wanted (user). New demo: two pads, 12 saucers, 82 s | py65 (quick, PAL and NTSC; the whole demo's states, `test_demo.py`); the real Ultimate: looks good (user), the new demo not reported |

Releases on GitHub: v0.2.0; test releases v0.1.0 to v0.1.8.

## Next (asked for)

Nothing asked for at the moment. Free: region 1 624 bytes, region 2 33, the load image about 8 KB.

## Later (ideas, not decided yet)

- Saucers that move and attack; waves or missions with rising difficulty.
- A title tune; a tune for the victory scene.
- The high scores on the USB stick through the Ultimate's command interface (not tried; the user: not now).
- Demo tape made after each gameplay change (the planner took 13-25 min for nine pads).
- 48 MHz boards: tried on the real Ultimate (18 Dec 2026, a test build writing `$8E` to `$D031`, the
  start screen's speed check relaxed): it does not keep up in NTSC nor in PAL (user). The display's
  lines are counted in 64 MHz cycles; 48 MHz would need its own display timing and less work a line.

