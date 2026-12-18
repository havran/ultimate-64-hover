# Brief for Claude Code: sprite multiplexer independent of turbo speed

Repo: `havran/ultimate-64-hover` (this repo; the "Patrol" game plan was `PLAN.md`, now in `docs/HISTORY.md`, the Lander
work is on branch `lander`). First read `CLAUDE.md` and the Patrol plan (`docs/HISTORY.md`). Their rules apply here too:
reply to the user in Slovak, write code and comments in English, label every number as measured
(py65 / VICE / Ultimate) or estimate, and push nothing.

## Goal

Write a reusable virtual-sprite multiplexer in `lib/spritemux.asm` that works, without code
changes, at any CPU speed on the Ultimate 64 (index 0-15 in the low bits of `$D031`, i.e. 1 MHz up
to the fastest setting: 48 MHz, 64 MHz on boards that have it, which the Elite-II used for the
Lander work does). It must work with badline timing both on and off (bit 7), on PAL and NTSC.
A test program `muxtest.prg` belongs with it.

Later use: crosshair, contacts, shots and explosions in the game "Patrol", possibly in a Lander
remake. V1 is only the library and the test; do not change the game or the Lander yet. (The Lander
today drives all 8 hardware sprites directly: the craft in 0-3, the exhaust in 4-7, y registers
written in `craft_show` after `wait_flip`. Moving it onto a multiplexer is a separate stage.)

## Context from the repo that must be respected

- The bitmap is double buffered by switching the VIC bank through `$DD00` (buffer A = bank 1,
  screen `$4000`; buffer B = bank 3, screen `$C000`). Consequences:
  - There are two sets of sprite pointers: `$43F8-$43FF` and `$C3F8-$C3FF`. Write both, so it does
    not matter which buffer is on screen.
  - Sprite graphics must sit at the same offset in both banks (the same pointer value =
    `(address & $3FFF) / 64`).
  - Memory is tight. Patrol: models in `$4400-$5FFF`, bitmaps at `$6000` and `$E000`, the HUD is
    planned at `$9000`. Lander: sprite data at `$4400-$45FF` (craft) and `$4500` (exhaust), code
    from `$4600`, height map `$9000`, tile map `$A000`, radar map `$B000`. Build the memory map from
    the `.lbl` files and propose where the multiplexer's sprite data goes (e.g. `$7F40-$7FFF` and
    `$FF40-$FFBF` have room for only a few blocks). If anything has to be moved, ask me first.
- `$01 = $35`, the IRQ vector is `$FFFE`. `lib/fps.asm` has the only raster IRQ today, at line 251
  (`fps_irq`: frame counter `vbl`, the one-second tick; it saves only A). According to the Patrol plan,
  splits at lines 65/66 and 202/203 will be added. The multiplexer must share one IRQ scheduler
  with them and must not delay them.
- **The buffer flip is done by the main loop, not by the IRQ.** `wait_flip` (`lib/video.asm`) waits
  until `vbl` changes (the line-251 IRQ happened), then writes `$DD00`; in "no sync" mode (SPACE)
  it flips at once, at any raster line. So "swap the schedule together with the bitmap" has to be
  designed for that: the swap (front/back pointers, plus re-arming the first compare) is done by
  the flip code under `sei`, then the first 8 sprites are written from there, and the IRQ chain
  only serves events for sprites 9 and up. State in the answer how you handle the no-sync case
  (tearing there is accepted, but the chain must never be left half-armed).
- The default is `TURBO = $8f` (set in `lib/init.asm`, highest speed, badline timing off).
- Zero page is shared: see `lib/zp.asm`, and `ship.asm` / `lander.asm` for their own ranges (the
  Lander uses `$02` and `$80-$fd`). List the free bytes per build and put the multiplexer's own
  variables where no build uses them; do not reuse the "temps after drawing" ranges.
- Toolchain: 64tass, the py65 harness (`TEST=1`; py65 is vendored in `tools/py65` and has
  `mpu.irq()`), VICE with stub ROMs as in `CLAUDE.md`. VICE has no Ultimate turbo, so in it you
  will only see the behaviour at 1 MHz; `x64sc` is cycle exact for the VIC-II sprite DMA, so the
  geometry constants can be measured there.

## Hard design rules (for speed independence)

1. No cycle counting: no delay loops, no NOP slides, no stable raster, no assumption that code
   "takes long enough". Time is learned only from `$D012` (and bit 8 in `$D011`).
2. Wait until the slot is free. At 48 MHz a write finishes in the same raster line in which the IRQ
   arrived. X, pointer and colour take effect on the next lines, so write them into a slot only when
   the old sprite in it has drawn its last line. Before the write, loop:

   ```
   - lda $d012
     cmp slotfree,x
     bcc -
   ```

   At 1 MHz this loop almost never waits; with turbo it prevents tearing.
3. Always write Y last. Order: X low byte, the `$D010` bit via read-modify-write for that slot
   only, pointer into both banks, colour, Y. The VIC fetches the pointer and the first data of a
   sprite in the line(s) before it is displayed, so "before its first line" really means "before
   the Y compare / DMA start of the line before"; that distance is part of `SPR_TOP_OFS` (rule 5).
4. Never miss an IRQ: if the next event is on a line `<= $D012 + 2` (the margin is a constant),
   serve it right away in the same IRQ and do not wait for a compare that has already passed.
5. Verify the sprite geometry constants in VICE, do not guess them: on which raster line a sprite
   with register Y starts to be drawn and on which it ends (height 21 lines), and the last line on
   which a pointer or X write is still safe for the old sprite. Store them as `SPR_TOP_OFS` and
   `SPR_BOT_OFS` and state in a comment how you measured them.
6. **8-bit raster range.** `$D012` alone only covers lines 0-255, and a sprite at Y > 235 ends
   after line 255 (PAL has 312 lines, NTSC 263). So: every compare in the multiplexer stays in the
   range 0-255; a sprite whose start line is beyond the visible area (> 250) is off; a slot whose
   old sprite ends after line 255 is never reused in that frame (the next sprite for it starts
   earlier than its `slotfree`, so it is dropped by the normal rule). Never compare a `slotfree`
   that wrapped past 255. Test it with sprites at Y 230-250.

## Design (you may change it, but justify why)

Data (N virtual sprites, `MUXN` default 32, max 48): `spr_xl[N]`, `spr_xh[N]` (9-bit X),
`spr_y[N]` (`$FF` = off), `spr_col[N]`, `spr_ptr[N]`. Statistics: `mux_shown`, `mux_dropped`.

API:

- `mux_init`: tables, hook into the shared IRQ scheduler.
- `mux_frame`: called once per frame from the main loop, after movement and before `wait_flip`. It
  sorts and builds the back schedule for the next frame.
- There are two schedules, front and back. The flip code swaps them at the same moment the bitmap
  is switched (see above), so the sprites match the 3D picture. If rendering did not finish in
  time (25/30 Hz), the old schedule stays and keeps being used.

Sort: insertion sort over the order from the last frame (almost sorted, so cheap). Use Cadaver's
article https://cadaver.github.io/rants/sprite.html as the reference for sorting and slot
assignment (check that the page is reachable and says what is claimed here).

Slot assignment: round-robin (the k-th sorted sprite goes to slot `k mod 8`). A sprite that would
start in its slot before its predecessor has finished (plus margin) is skipped and counted in
`mux_dropped`. Flicker on overflow (alternating the skipped ones) is optional, only in V2.

IRQ:

- The first 8 sorted sprites are written directly when the schedule is swapped, unused slots are
  switched off in `$D015`.
- Then one event for each sprite from the 9th up: IRQ line = `max(slotfree, ...) - lookahead`; in
  the handler wait according to rule 2, write according to rule 3, and serve every further event
  that is already due (rule 4).
- If it is already too late (`$D012` is past the start of the new sprite), skip the sprite and
  count it. Never write it in the wrong place.
- Shared scheduler: a merged list of fixed events (splits, 251) and multiplexer events; the next
  compare = the nearest of them. On a tie the split wins. With `MUX=0` (the default) the IRQ code
  and every existing build must stay byte-identical, so put all changes under `.if MUX`.
- Own zero page, save A/X/Y.

Out of scope for V1: Y expansion, priorities, collisions, sprites in the borders.

## Tests (in this order, each step must pass)

1. Python reference `ref/spritemux.py`: sort, slot assignment, drops and the schedule (a list of
   writes with their target line). This is the specification.
2. py65: match with the reference. `mux_frame` with `TEST=1` must produce the same schedule as the
   reference on several scenes: random, all on one line, a dense column, empty, N = 1, N = max,
   and sprites at Y 230-250 (rule 6). Check that the test is not vacuous (break the sort, the slot
   rule and a margin on purpose and see each caught).
3. py65, timing model, the key speed-independence test. With `ObservableMemory` map `$D011/$D012`
   to a simulated raster: `line = (CPU cycles / S) / CYCLES_PER_LINE` (PAL 63/312, NTSC 65/263).
   Deliver an IRQ with `mpu.irq()` when the simulated raster reaches the compare and the I flag is
   clear (add the 7-cycle entry cost). Record every write to `$D000-$D02E` and to the pointers,
   together with the line on which it happened. Run for `S` in {1, 2, 4, 8, 16, 32, 48, 64}, PAL
   and NTSC, and verify:
   - X, pointer and colour of a slot are written only after the old sprite in the slot has ended,
   - the Y of a new sprite is written before its first line (with the fetch distance of rule 3),
   - the dropped sprites match the reference. At S = 1 more may be dropped (slow IRQ), but at
     higher speeds not more than at lower ones.
   - Optional: a badline model (40 cycles stolen every 8th line in the display area) for `$0f`
     against `$8f`. It is only a model, so label the result as such. The model also cannot say
     whether the Ultimate slows VIC register access in turbo; that is what test 5 is for.
4. VICE (1 MHz): screenshot of `muxtest.prg` with `STOPAT`, e.g. 32 sprites in columns with
   different colours. Check that nothing tears and that `SPR_TOP_OFS`/`SPR_BOT_OFS` are right.
5. Real Ultimate: I run it. Give me the exact command (`run_ultimate.ps1`). `muxtest.prg` has
   controls: cursor left/right (or `<` `>`) = speed index into `$D031` (0-15, 16 values do not fit
   the number keys), `B` = toggle the badline bit, `+` / `-` (or F1/F3) = number of sprites. The
   screen shows the speed index, `mux_dropped` and FPS (reuse the digit routine from `lib/fps.asm`
   if possible). During the multiplexer IRQ set the border colour (`$D020`) as a timing bar. I
   will describe the result to you afterwards.

## Done when

- tests 1-3 pass for all S and both video standards,
- the VICE screenshot is clean,
- `muxtest.prg` exists, `build.ps1` and the README are updated (a section on the multiplexer and
  the sprite memory map),
- it is written down what is verified and what is not (above all real turbo and badline timing on
  the machine),
- the demos (`cube`, `ship*`, `viewer`, `lander_*`) are unchanged. The `.prg` files are not in git,
  so copy the current ones to a temporary folder before you start and compare byte for byte
  with the build after the change.

## Questions to ask me before writing any 6502 code

- Where to put the sprite data (see the memory notes above) and how many different sprite frames
  are needed?
- Default `MUXN`: is 32 enough?
- Should V1 already hook into the raster split from stage 1 of the Patrol plan, or is it enough that the
  scheduler supports fixed events?
- How should the no-sync flip (SPACE) behave with the multiplexer: tear, or wait for line 251
  when the multiplexer is on?
