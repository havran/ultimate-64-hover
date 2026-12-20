; The game: visit all nine pads (spec: mega/mission.py, and tick() in mega/ref_land.py).
;
;   game_new      a new game: pad 1 visited, three lives; ends in fly_start
;   game_tick     one tick's clock; carry set if it started a new game
;   game_again    after a crash: back on the pad last stood on, or a new game with no life left
;   game_arrive   the craft stands on a pad
;   hud_update    the bar and the gauge into the text screen: what changes now and then when it
;                 did, the two speeds every time
;   pad_find      which pad's number is in view (part of draw_land)
;   pad_row       after a row of tiles: the number, if this is the pad's nearest row

game_new
        lda #1
        sta m_visited
        lda #0
        sta m_visited + 1
        sta m_score
        sta m_score + 1
        sta m_sub
        sta m_win
        lda #GK_LIVES
        sta m_lives
        lda #GK_BONUS
        sta m_bonus
        lda #GK_TARGET0
        sta m_target
        lda #1
        sta m_dirty
        jmp fly_start

game_tick
        inc m_sub
        lda m_sub
        cmp #GK_BONUS_TICKS
        bcc +
        lda #0
        sta m_sub
        lda m_bonus
        beq +
        dec m_bonus
+       lda m_win               ; all nine visited: a while, then a new game
        beq +
        dec m_win
        bne +
.if TEST
        jsr game_new
        sec
        rts
.else
        lda #2                  ; the victory scene, the high scores, the start screen
        jmp game_over           ; (land.asm)
.fi
+       clc
        rts

game_again
        lda m_lives
.if TEST
        beq game_new
.else
        bne +
        lda #3                  ; the high scores, the start screen
        jmp game_over
+
.fi
        lda f_pad
        pha
        jsr fly_start           ; a full tank, standing still
        lda #GK_BONUS
        sta m_bonus
        pla
        sta f_pad
        tax
        lda spawn_x0,x
        sta camx
        lda spawn_x1,x
        sta camx + 1
        lda spawn_x2,x
        sta f_xh
        lda spawn_z0,x
        sta camz
        lda spawn_z1,x
        sta camz + 1
        lda spawn_z2,x
        sta f_zh
        lda spawn_alt,x
        sta f_alt + 1
        rts

game_arrive
        jsr craftcell
        lda #0
        sta nskip
        sta nskip + 1
        jsr nearest             ; the pad under the craft
        ldx nidx
        stx f_pad
        lda m_visited
        and bitlo,x
        bne adone
        lda m_visited + 1
        and bithi,x
        bne adone
        lda m_visited
        ora bitlo,x
        sta m_visited
        lda m_visited + 1
        ora bithi,x
        sta m_visited + 1
        clc                     ; score += 100 + the fuel left + the time bonus
        lda f_fuel + 1
        adc #100
        adc m_score
        sta m_score
        bcc +
        inc m_score + 1
+       clc
        lda m_bonus
        adc m_score
        sta m_score
        bcc +
        inc m_score + 1
+       lda #GK_BONUS
        sta m_bonus
        lda m_visited           ; the next target: the nearest pad left
        sta nskip
        lda m_visited + 1
        sta nskip + 1
        jsr nearest
        lda nidx
        sta m_target
        bpl +
        lda #GK_WIN
        sta m_win
+       lda #1
        sta m_dirty
adone   rts

; ------------------------------------------------------------ the text around the picture
; The game's own characters (spec: hud_cells in mega/mission.py): the screen's row 0 is over the
; picture, rows 1 and 2 under it. The words and the colours that never change are set once (the
; screen's first image is textscreen, the colours are copy_rects').
SCREEN  = $0400                 ; the first 128 bytes of the tables' page hold the three rows
COLOUR  = $d800

hud_update
        jsr fuel_gauge
        lda m_dirty
        bne +
        jmp hud_speed
+       lda #0
        sta m_dirty
        ldx #GK_LIVES - 1       ; the craft left, two characters each
        ldy #2 * (GK_LIVES - 1)
hlife   cpx m_lives
        bcc hship
        lda #GK_BLANK
        sta SCREEN + GK_LIFE_COL,y
        sta SCREEN + GK_LIFE_COL + 1,y
        bne hlnext
hship   lda gship
        sta SCREEN + GK_LIFE_COL,y
        lda gship + 1
        sta SCREEN + GK_LIFE_COL + 1,y
hlnext  dey
        dey
        dex
        bpl hlife

        ldx #NPADS - 1          ; the nine numbers, side by side
hsquare lda m_visited           ; red, green once visited, white the target
        and bitlo,x
        bne hsgreen
        lda m_visited + 1
        and bithi,x
        bne hsgreen
        lda #GK_RED
        .byte $2c               ; bit: skip the next instruction
hsgreen lda #GK_GREEN
        cpx m_target
        bne +
        lda #GK_WHITE
+       sta hbits
        lda gsq,x
        sta SCREEN + GK_SQUARE_COL,x
        lda hbits
        sta COLOUR + GK_SQUARE_COL,x
        dex
        bpl hsquare

        lda m_score             ; the score, four digits
        sta hsrc
        lda m_score + 1
        sta hcount
        ldy #GK_SCORE_COL
        ldx #0
        jsr hnum

; the height over the ground, then the speeds: green while the craft may land with them
hud_speed
        sec
        lda f_alt + 1
        sbc f_gfloor
        bcs +
        lda #0
+       sta hsrc
        tay
        jsr altcol              ; (lowcode.asm)
        lda #0
        sta hcount
        ldy #GK_ALT_COL
        ldx #2
        jsr hnum
        ldx #f_vz - f_vel       ; the faster one sideways
        jsr habs
        lda hsrc
        sta hmax
        lda hcount
        sta hmax + 1
        ldx #f_vx - f_vel
        jsr habs
        lda hmax
        cmp hsrc
        lda hmax + 1
        sbc hcount
        bcc +
        lda hmax
        sta hsrc
        lda hmax + 1
        sta hcount
+       lda #<F_LANDVH
        cmp hsrc
        lda #>F_LANDVH
        sbc hcount
        jsr hcolour
        ldx #2
-       sta COLOUR + GK_SIDE_COL,x
        dex
        bpl -
        ldx #3
-       lsr hcount
        ror hsrc
        dex
        bne -
        ldy #GK_SIDE_COL
        ldx #2
        jsr hnum

        ldx #f_vy - f_vel
        jsr habs
        ldy #GK_UP
        sec                     ; (rising is never too fast)
        lda f_vy + 1
        bpl +
        ldy #GK_DOWN
        lda #<F_LANDVY
        cmp hsrc
        lda #>F_LANDVY
        sbc hcount
+       sty hn
        jsr hcolour
        ldx #3
-       sta COLOUR + GK_VERT_COL,x
        dex
        bpl -
        ldx hn
        lda gd,x
        sta SCREEN + GK_VERT_COL
        lsr hcount
        ror hsrc
        lsr hcount
        ror hsrc
        ldy #GK_VERT_COL + 1
        ldx #2
        jmp hnum

; hnum (in the stack page), habs and altcol (in page 3): lowcode.asm

; A = green with the carry set, else red
hcolour lda #GK_GREEN
        bcs +
        lda #GK_RED
+       rts

        .section sc_hole_a      ; (in a hole of engine.asm)
; the gauge: a cell for every 512 of fuel, the last one in quarters (a last drop still shows)
fuel_gauge
        lda f_fuel
        asl a
        lda f_fuel + 1
        rol a                   ; fuel >> 7: 0 .. 128
        sta hbits
        lsr a
        lsr a
        lsr a
        lsr a
        sta hdig                ; and its 16th ...
        lsr a                   ; (the carry: the 16th's low bit, rounds the half up)
        adc hdig                ; ... and half of it more: 0 .. 140 quarter cells
        adc hbits
        bne gset
        lda f_fuel              ; (less than 128: the high byte is 0)
        beq gset
        lda #1
gset    tay
        and #3
        sta hbits               ; the quarters of the last cell
        tya
        lsr a
        lsr a
        sta hdig                ; the whole cells
        lda #GK_GREEN | 8       ; multicolour: the colour RAM from 8 up
        ldy f_fuel + 1
        cpy #GK_HALF
        bcs +
        lda #GK_YELLOW | 8
        cpy #GK_QUARTER
        bcs +
        lda #GK_RED | 8
+       sta hgcol
        ldx #GK_BAR_CELLS - 1
gloop   ldy #4                  ; the double pixels lit in this cell
        cpx hdig
        bcc gfull
        bne gnone
        ldy hbits
        bne gfull               ; a part of a cell
gnone   ldy #0
        lda #GK_DGREY           ; an empty cell: all of it, dark grey
        bne gput
gfull   lda hgcol
gput    sta COLOUR + GK_BAR_AT,x
        lda gbar,y
        sta SCREEN + GK_BAR_AT,x
        dex
        bpl gloop
        rts
        .send sc_hole_a

bitlo   .byte 1, 2, 4, 8, 16, 32, 64, 128, 0
bithi   .byte 0, 0, 0, 0, 0, 0, 0, 0, 1
pow_lo  .byte <10000, <1000, <100, <10, <1
pow_hi  .byte >10000, >1000, >100, >10, >1

; ------------------------------------------------------------ the number on a pad
; pad_row, pad_find, pad_number run with $01 = $34
pad_find
        lda #255
        sta dg_row
        lda camtx               ; the view's first column in the world
        sec
        sbc #TILESX / 2
        sta dg_x0
        lda f_xh
        sbc #0
        sta dg_x0 + 1
        ldx #NPADS - 1
pfloop  sec
        lda pad_xl,x
        sbc dg_x0
        tay
        lda pad_xh,x
        sbc dg_x0 + 1
        and #1
        bne pfnext
        cpy #TILESX - PADN + 1
        bcs pfnext
        sty dg_col
        sec
        lda pad_zl,x
        sbc camtz
        tay
        lda pad_zh,x
        sbc f_zh
        and #1
        bne pfnext
        cpy #TILESZ - PADN + 1
        bcs pfnext
        sty dg_row
        stx dg_pad
        cpy c_srow              ; the craft goes over the number
        bcs +
        sty c_srow
+       rts
pfnext  dex
        bpl pfloop
        rts

pad_row lda krow
        cmp dg_row
        beq pad_number
        rts

; the digit of pad dg_pad, in the view's column dg_col and row dg_row, as rectangles on the ground
pad_number
        lda fogget + 1          ; the row's fog
        sta ofog + 1
        lda fogget + 2
        sta ofog + 2
        lda dg_row              ; base of 1/z: ZNEAR - fz + 32 * row
        asl a
        asl a
        asl a
        asl a
        asl a
        sta dg_zb
        lda #0
        rol a
        sta dg_zb + 1
        clc
        lda dg_zb
        adc #<ZNEAR
        sta dg_zb
        lda dg_zb + 1
        adc #>ZNEAR
        sta dg_zb + 1
        sec
        lda dg_zb
        sbc fz
        sta dg_zb
        lda dg_zb + 1
        sbc #0
        sta dg_zb + 1
        lda dg_col              ; base of x: 32 * column - HALFW - fx
        asl a
        asl a
        asl a
        asl a
        asl a
        sta dg_xb
        lda #0
        rol a
        sta dg_xb + 1
        sec
        lda dg_xb
        sbc #<HALFW
        sta dg_xb
        lda dg_xb + 1
        sbc #>HALFW
        sta dg_xb + 1
        sec
        lda dg_xb
        sbc fx
        sta dg_xb
        lda dg_xb + 1
        sbc #0
        sta dg_xb + 1
        ldx dg_pad
        lda c_camh
        sec
        sbc pad_h,x
        sta dg_h
        lda m_visited           ; red, or green once visited
        and bitlo,x
        bne pgreen
        lda m_visited + 1
        and bithi,x
        bne pgreen
        lda #DIGIT_RED
        bne +
pgreen  lda #DIGIT_GREEN
+       jsr ocolour
        ldx dg_pad
        lda rect_first,x
        sta dg_i
        lda rect_first + 1,x
        sta dg_end
prect   ldx dg_i                ; near left, far left, far right, near right
        lda rect_z0,x
        jsr dg_line
        ldx dg_i
        lda rect_x0,x
        ldy #0
        jsr dg_point
        ldx dg_i
        lda rect_x1,x
        ldy #3
        jsr dg_point
        ldx dg_i
        lda rect_z1,x
        jsr dg_line
        ldx dg_i
        lda rect_x0,x
        ldy #1
        jsr dg_point
        ldx dg_i
        lda rect_x1,x
        ldy #2
        jsr dg_point
        ldx #3
-       txa
        clc
        adc #OSLOT
        sta face_index,x
        dex
        bpl -
        jsr tri_face
        inc dg_i
        lda dg_i
        cmp dg_end
        bne prect
        rts

; the line A units behind the pad's near edge: dg_r = 1/z there, dg_y = its row on the screen
dg_line clc
        adc dg_zb
        tax
        lda dg_zb + 1
        adc #>recipz
        sta dgr + 2
dgr     lda recipz,x            ; (page patched)
        sta dg_r
        tay
        lda dg_h
        jsr umul
        asl prod
        lda prod + 1
        rol a
        tax
        lda #0
        rol a
        sta dg_y + 1
        txa
        clc
        adc #SCR_CY
        sta dg_y
        bcc +
        inc dg_y + 1
+       rts

; point Y of the slots: A units right of the pad's left edge, on dg_line's line
dg_point
        sty dg_slot
        clc
        adc dg_xb
        sta dg_u
        lda dg_xb + 1
        adc #0
        sta dg_neg
        beq +
        lda #0                  ; its size fits a byte
        sec
        sbc dg_u
        sta dg_u
+       lda dg_u
        ldy dg_r
        jsr umul
        lda prod                ; q = prod >> 7, C = the remainder was not zero
        asl a
        sta dg_u
        lda prod + 1
        rol a
        sta prod
        lda #0
        rol a
        sta prod + 1
        lda dg_neg
        beq dgadd
        lda dg_u                ; towards minus infinity: -(q + (remainder <> 0))
        cmp #1
        lda prod
        adc #0
        eor #$ff
        sta prod
        lda prod + 1
        adc #0
        eor #$ff
        sta prod + 1
        inc prod
        bne dgadd
        inc prod + 1
dgadd   ldx dg_slot
        clc
        lda prod
        adc #<SCR_CX
        sta scrxlo + OSLOT,x
        lda prod + 1
        adc #>SCR_CX
        sta scrxhi + OSLOT,x
        lda dg_y
        sta scrylo + OSLOT,x
        lda dg_y + 1
        sta scryhi + OSLOT,x
        rts

m_visited .word 1
m_target  .byte 0
m_lives   .byte GK_LIVES
m_score   .word 0
m_bonus   .byte GK_BONUS
m_sub     .byte 0
m_win     .byte 0
m_dirty   .byte 1

hn      .byte 0
hsrc    .byte 0
hcount  .byte 0
hdig    .byte 0
hbits   .byte 0
hgcol    .byte 0
hmax    .word 0

dg_row  .byte 255
dg_col  .byte 0
dg_pad  .byte 0
dg_x0   .word 0
dg_zb   .word 0
dg_xb   .word 0
dg_h    .byte 0
dg_r    .byte 0
dg_y    .word 0
dg_u    .byte 0
dg_neg  .byte 0
dg_slot .byte 0
dg_i    .byte 0
dg_end  .byte 0
