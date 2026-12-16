; The game: visit all nine pads (spec: mega/mission.py, and tick() in mega/ref_land.py).
;
;   game_new      a new game: pad 1 visited, three lives; ends in fly_start
;   game_tick     one tick's clock; carry set if it started a new game
;   game_again    after a crash: back on the pad last stood on, or a new game with no life left
;   game_arrive   the craft stands on a pad
;   hud_update    the bar under the landscape into the picture: what changes now and then when it
;                 did, the two speeds every time
;   pad_find      which pad's number is in view (part of draw_land)
;   pad_row       after a row of tiles: the number, if this is the pad's nearest row
;
; The bar's rows lie under CLIPBOT: nothing else draws there, so it is written only on a change.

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
        jsr game_new
        sec
        rts
+       clc
        rts

game_again
        lda m_lives
        beq game_new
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

; ------------------------------------------------------------ the bar
hud_update
        lda #0
        sta wptr
        jsr fuel_gauge          ; (gauge_hud.asm)
        lda m_dirty
        bne +
        jmp hud_speed
+       lda #0
        sta m_dirty
        jsr fuel_label

        ldx #2                  ; the craft left
hlife   stx hn
        lda lifecol,x
        sta hucol
        lda #0
        sta hsrc
        lda #GK_SHIP_TOP
        sta hrownum
-       ldy hucol
        ldx hsrc
        lda #6
        sta hcount
-       lda hn
        cmp m_lives
        lda #0
        bcs +
        lda shipimg,x
+       jsr hput
        inx
        iny
        dec hcount
        bne -
        stx hsrc
        inc hrownum
        lda hrownum
        cmp #GK_SHIP_TOP + 8
        bne --
        ldx hn
        dex
        bpl hlife

        ldx #NPADS - 1          ; the nine numbers
hsquare stx hn
        lda m_visited           ; red, or green once visited
        and bitlo,x
        bne +
        lda m_visited + 1
        and bithi,x
        bne +
        lda #GK_RED * $11
        bne ++
+       lda #GK_GREEN * $11
+       sta hbg
        lda sqcol,x
        sta hucol
        lda #11
        sta hrownum
hsrow   ldy hucol
        ldx #SQUARE_W - 1
hsbyte  lda hn                  ; the target has a frame
        cmp m_target
        bne hsfill
        cpx #0
        beq hswhite
        cpx #SQUARE_W - 1
        beq hswhite
        lda hrownum
        beq hswhite
        cmp #11
        beq hswhite
hsfill  lda hbg
        .byte $2c               ; bit: skip the next instruction
hswhite lda #GK_WHITE * $11
        jsr hput
        iny
        dex
        bpl hsbyte
        dec hrownum
        bpl hsrow
        inc hucol
        inc hucol
        lda #GK_WHITE * $11
        sta hfg
        ldx hn
        inx                     ; the digit
        txa
        jsr glyph
        ldx hn
        dex
        bpl hsquare

        lda #0                  ; the score, four digits
        sta hbg
        lda #GK_WHITE * $11
        sta hfg
        lda m_score
        sta hsrc
        lda m_score + 1
        sta hcount
        lda #SCORE_BYTE
        sta hucol
        ldx #0
        jsr hnum

; the speeds: green while the craft may land with them
hud_speed
        lda #0
        sta hbg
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
        ldx #3
-       lsr hcount
        ror hsrc
        dex
        bne -
        lda #HICON_BYTE
        sta hucol
        lda #10                 ; "<>"
        jsr glyph
        lda #HICON_BYTE + 4
        sta hucol
        lda #11
        jsr glyph
        lda #HSPEED_BYTE
        sta hucol
        ldx #1
        jsr hnum

        ldx #f_vy - f_vel
        jsr habs
        ldy #12                 ; up
        sec                     ; (rising is never too fast)
        lda f_vy + 1
        bpl +
        iny                     ; down
        lda #<F_LANDVY
        cmp hsrc
        lda #>F_LANDVY
        sbc hcount
+       sty hn
        jsr hcolour
        lsr hcount
        ror hsrc
        lsr hcount
        ror hsrc
        lda #VICON_BYTE
        sta hucol
        lda hn
        jsr glyph
        lda #VSPEED_BYTE
        sta hucol
        ldx #1

; the number in hsrc / hcount from the power of ten X on, from column hucol on
hnum    stx hn
        lda #255
        sta hrownum             ; the digit
-       inc hrownum
        ldx hn
        sec
        lda hsrc
        sbc pow_lo,x
        tay
        lda hcount
        sbc pow_hi,x
        bcc +
        sta hcount
        sty hsrc
        bcs -
+       lda hrownum
        jsr glyph
        lda hucol
        clc
        adc #4
        sta hucol
        ldx hn
        inx
        cpx #4
        bne hnum
        rts

; hfg = green with the carry set, else red
hcolour lda #GK_GREEN * $11
        bcs +
        lda #GK_RED * $11
+       sta hfg
        rts

; hsrc / hcount = |velocity at f_vel + X|
habs    lda f_vel,x
        sta hsrc
        lda f_vel + 1,x
        sta hcount
        bpl +
        sec
        lda #0
        sbc hsrc
        sta hsrc
        lda #0
        sbc hcount
        sta hcount
+       rts

; glyph A at byte column hucol, rows 1 .. 10, hfg on hbg
glyph   sta hdig
        asl a
        asl a
        clc
        adc hdig
        sta hdig                ; its first row in the font
        lda #1
        sta hrownum
        lda #5
        sta hleft
grow1   ldx hdig
        lda font,x
        sta hbits
        ldy hucol
        ldx #3
gcol    lda hbg
        asl hbits
        bcc +
        lda hfg
+       jsr hput
        inc hrownum
        jsr hput
        dec hrownum
        iny
        dex
        bne gcol
        inc hrownum
        inc hrownum
        inc hdig
        dec hleft
        bne grow1
        rts

; byte A at column Y of the bar's row hrownum; keeps A, X, Y
hput    pha
        lda hrownum
        clc
        adc hpage
        sta wptr + 1
        pla
        sta (wptr),y
        rts

bitlo   .byte 1, 2, 4, 8, 16, 32, 64, 128, 0
bithi   .byte 0, 0, 0, 0, 0, 0, 0, 0, 1
pow_lo  .byte <1000, <100, <10, <1
pow_hi  .byte >1000, >100, >10, >1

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
hucol    .byte 0
hsrc    .byte 0
hrownum .byte 0
hcount  .byte 0
hbg     .byte 0
hdig    .byte 0
hleft   .byte 0
hbits   .byte 0
hfg     .byte 0
hpage   .byte BUF + HUD_TOP      ; the page of the row hput's hrownum counts from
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
