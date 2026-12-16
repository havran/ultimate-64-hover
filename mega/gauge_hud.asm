; The fuel gauge in the picture's last rows (spec: gauge in mega/mission.py), in two more blocks of
; 96 bytes behind the pixels of those rows (land.asm loads them there).

        .logical HUDTAB + 6 * 256
; the bar: a byte for every 128 of fuel (a last drop still shows one), the rest dark
fuel_gauge
        lda f_fuel
        asl a
        lda f_fuel + 1
        rol a                   ; fuel >> 7
        bne gset
        lda f_fuel
        ora f_fuel + 1
        beq gset
        lda #1
gset    sta fg_n
        ldy #GK_GREEN * $11
        lda f_fuel + 1
        cmp #GK_HALF
        bcs +
        ldy #GK_YELLOW * $11
        cmp #GK_QUARTER
        bcs +
        ldy #GK_RED * $11
+       sty fg_c
        ldx #GK_BAR_BYTES - 1
gloop   lda #GK_DGREY * $11
        cpx fg_n
        bcs +
        lda fg_c
+       .for gy = GK_BAR_TOP, gy < GK_BAR_END, gy += 1
        sta (BUF + FUEL_TOP + gy) * 256 + GK_BAR_BYTE,x
        .next
        dex
        bpl gloop
        rts
fg_n    .byte 0
fg_c    .byte 0
        .cerror * > HUDTAB + 6 * 256 + 96, "the fuel gauge does not fit its block"
        .fill HUDTAB + 6 * 256 + 96 - *, 0
        .here

        .logical HUDTAB + 7 * 256
; "FUEL", drawn when the bar at the top is drawn anew
fuel_label
        lda #BUF + FUEL_TOP
        sta hpage
        lda #GK_WHITE * $11
        sta hfg
        lda #0
        sta hbg
        lda #GK_LABEL_BYTE
        sta hucol
        lda #14                 ; the glyphs F U E L
        sta fg_g
-       lda fg_g
        jsr glyph
        lda hucol
        clc
        adc #4
        sta hucol
        inc fg_g
        lda fg_g
        cmp #18
        bne -
        lda #BUF + HUD_TOP
        sta hpage
        rts
fg_g    .byte 0
        .cerror * > HUDTAB + 7 * 256 + 96, "the gauge's label does not fit its block"
        .fill HUDTAB + 7 * 256 + 96 - *, 0
        .here
