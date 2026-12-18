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

Test releases: v0.1.0 to v0.1.4 on GitHub.

## Next (asked for)

| # | step | done when |
|---|---|---|
| 13 | HUD rework. Top: `lives  PLATFORMS 1 2 3 4 5 6 7 8 9  SCORE 00000`. Bottom: `FUEL [bar] ALT 000` and `HSP 040  VSP ^015`. Needs letter characters and a new raster split; memory check first | matches the reference, no shifted rows on the machine |
| 14 | Pad number painted in the middle of the pad | visible from every side, reference equal |
| 15 | Fuel gauge: the last lit cell grey instead of black | looks right on the machine |
| 16 | Bigger explosion | needs memory (see 17) |
| 17 | Free memory: find space for 13 and 16 (regions are full; stack page and page 3 are used for copied code) | `.cerror` passes with room left |

## Later (ideas, not decided yet)

- Saucers that move and attack; waves or missions with rising difficulty.
- A high score table; a title tune.
- Demo tape made after each gameplay change (the planner takes 13-25 min).
- 48 MHz boards: measure whether 25 pictures a second still hold.
- Release v0.2 when 13-15 are done.
