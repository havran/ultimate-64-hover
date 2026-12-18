; The exhaust: the particles of ref/lander_plume.py (../plume.asm moves them the same way), here as
; spans of 2 x 1 pixels behind the craft (spec: particles() and render() in mega/ref_land.py).
;
;   plume_clear  a new start: all particles gone
;   plume_step   one tick of the world, with f_emit, f_vyb and f_exv ($01 = $34)
;   plume_draw   into the rows' lists, before the craft's faces go there ($01 = $34)
;
; A particle's place is in half pixels of the sprite canvas it had: x = 0 .. 47 pixels, y = 0 .. 83
; half lines. A row whose list already holds many spans takes none (PL_ROOMCNT), so the craft's fit.

PLUME   = $d200                 ; under the I/O: five arrays of PL_NP
pl_x    = PLUME
pl_y    = PLUME + PL_NP
pl_vx   = PLUME + 2 * PL_NP
pl_vy   = PLUME + 3 * PL_NP
pl_age  = PLUME + 4 * PL_NP     ; 0 = free

plume_clear
        lda #PL_SEED
        sta pl_rng
        lda #$34
        sta $01
        ldx #PL_NP - 1
        lda #0
-       sta pl_age,x
        dex
        bpl -
        lda #$35
        sta $01
        rts

plume_step
        ldx #PL_NP - 1
plmove  lda pl_age,x
        beq plnext
        clc
        adc #1
        cmp #PL_LIFE + 1
        bcs plkill
        sta pl_age,x
        lda pl_x,x
        clc
        adc pl_vx,x
        cmp #48                 ; (a negative result wraps to the top)
        bcs plkill
        sta pl_x,x
        lda pl_y,x
        clc
        adc pl_vy,x
        cmp #84
        bcs plkill
        sta pl_y,x
        bcc plnext
plkill  lda #0
        sta pl_age,x
plnext  dex
        bpl plmove
        lda f_emit
        beq pldone
        sta plleft
        ldx #0
plfind  lda pl_age,x
        bne plskip
        lda pl_rng              ; the next random number
        lsr a
        bcc +
        eor #$b8
+       sta pl_rng
        lda f_exv
        cmp #$80
        bne plnorm
        jsr pl_burst            ; an explosion: every way
        jmp plset
plnorm  lda pl_rng
        and #3
        tay
        lda p_jx,y
        clc
        adc f_exv
        sta pl_vx,x
        lda pl_rng
        lsr a
        lsr a
        and #1
        clc
        adc f_vyb
        sta pl_vy,x
plset   lda #PL_EX2
        sta pl_x,x
        lda #PL_EY2
        sta pl_y,x
        lda #1
        sta pl_age,x
        dec plleft
        beq pldone
plskip  inx
        cpx #PL_NP
        bcc plfind
pldone  rts

plume_draw
        lda c_rb2               ; the craft's centre is on line SCR_CY + (below * R0 >> 7)
        ldy #C_RECIP0
        jsr umul
        lda prod + 1
        clc
        adc c_yoff
        clc
        adc #PL_TOP             ; ... and the particles' y = 0 a few lines above it
        sta pltop
        lda #0
        sta p0
        ldx #0
pdloop  lda pl_age,x
        beq pdnext
        lda pl_y,x
        lsr a
        clc
        adc pltop
        cmp #CLIPBOT
        bcs pdnext
        cmp #CLIPTOP
        bcc pdnext
        tay
        lda cnt,y
        beq pdnext              ; the list is full
        cmp #PL_ROOMCNT
        bcs pdnext
        sty plrow
        tya
        clc
        adc #BUF
        sta p0 + 1
        lda pl_age,x            ; white, then yellow, then dark grey
        cmp #4
        bcs +
        ldy #PL_WHITE
        bne ++
+       cmp #8
        ldy #PL_DARK
        bcs +
        ldy #PL_YELLOW
+       lda pidtab,y
        sta plpat
        lda pl_x,x
        clc
        adc #PL_OX
        lsr a                   ; the byte; carry: an odd pixel, so both ends are odd
        sta plfirst
        bcc +
        lda plpat
        ora #$c0
        sta plpat
+       ldy plrow
        lda cnt,y
        tay
        lda plfirst
        sta (p0),y
        iny
        clc
        adc #1
        sta (p0),y
        iny
        lda plpat
        sta (p0),y
        iny
        tya
        ldy plrow
        sta cnt,y
pdnext  inx
        cpx #PL_NP
        bne pdloop
        rts

pl_rng  .byte 0
f_emit  .byte 0                 ; particles to throw out this tick
f_vyb   .byte 0                 ; their speed down, half lines a tick
f_exv   .byte 0                 ; and sideways, pixels a tick
p_jx    .byte 0, 1, 255, 0
pltop   .byte 0
plleft  .byte 0
plrow   .byte 0
plpat   .byte 0
plfirst .byte 0
