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

Test releases: v0.1.0 to v0.1.7 on GitHub.

## Next (asked for)

| # | step | done when |
|---|---|---|
| 20 | Back to the start screen: the demo's end by the player and Run/Stop + Restore (a game reset, any time) restart the program from a copy of its image in REU bank 2 (about 50 KB at offset `$2000`, DMA back in about 12 ms, then the entry); the start screen then shows its list at once (no pauses, no waiting for the turbo). Needs about 45 bytes of resident code (the restore, the NMI check of Run/Stop) while the free bytes are in pieces (region 1 12, region 2 2, stack page 3, page 2 7, `$0478` 8): free memory first, e.g. a shared table-driven REU transfer for the demo's tape and the restore (step 19) | PLAN only, not started |
| 18 | Bigger explosion | needs memory (see 19) |
| 19 | Free memory for 18 (regions: region 1 has 13 bytes, region 2 3, the stack page keeps 33 bytes for the stack (deepest seen 16), page 3 is full; 13 took `hnum` to the stack page and `habs`, `altcol` to page 3) | `.cerror` passes with room left |

## Later (ideas, not decided yet)

- Saucers that move and attack; waves or missions with rising difficulty.
- A high score table; a title tune.
- Demo tape made after each gameplay change (the planner takes 13-25 min).
- 48 MHz boards: measure whether 25 pictures a second still hold.
- Release v0.2 when 13-15 are done.
