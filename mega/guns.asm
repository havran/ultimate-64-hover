; The guns, the part that stays with the code: the buttons and the barrels on the craft's model
; (spec: barrel() in mega/ref_land.py). The shots themselves are in shots.asm.
;
;   buttons   joyval: the joystick turns and tilts, its button fires the guns, the E key is the engine
;   barrels   into the rows' lists ($01 = $34); A = 0 the ones behind the craft, $80 before it

QSLOT   = NCRAFT + C_NVERT              ; four screen points behind the craft's: a barrel's corners

buttons lda #$fd                        ; column 1 of the keyboard: E is its bit 6
        sta $dc00
        lda $dc01
        and #$40
        beq +
        lda #$ff
        bne ++
+       lda #$ef                        ; bit 4 low: the engine
+       sta c_tmp
        lda #$ff                        ; port A all high: the joystick pulls lines low
        sta $dc00
        lda $dc00
        and #$1f
        cmp #$10                        ; carry: the joystick's button is up
        bcc +
        ora #$20                        ; up: bit 5 (the guns) stays high
+       ora #$d0                        ; bit 4 is the key's now
        and c_tmp
        and joyinj
        eor #$ff
        and #$3f
        sta joyval                      ; bit 0 up, 1 down, 2 left, 3 right, 4 the engine, 5 the guns
        rts

; ------------------------------------------------------------ the barrels
; a line two pixels thick from a barrel's base to its tip (screen points of the craft's model),
; as a quad running clockwise: flat ones are thick downwards, steep ones to the right
barrels sta bside
        ldx #C_NVERT - 4
        jsr barrel1
        ldx #C_NVERT - 2
barrel1 lda c_rz,x                      ; behind the craft: the base farther than its centre
        beq +
        bmi +
        lda #0
        beq ++
+       lda #$80
+       cmp bside
        beq +
        rts
+       txa
        clc
        adc #NCRAFT
        sta bbase
        tay
        lda scrxlo + 1,y
        sec
        sbc scrxlo,y
        sta bdx
        bpl +
        eor #$ff
        clc
        adc #1
+       sta c_tmp
        lda scrylo + 1,y
        sec
        sbc scrylo,y
        sta bdy
        bpl +
        eor #$ff
        clc
        adc #1
+       cmp c_tmp
        beq bflat
        bcc bflat
        ldx #8                          ; steep: the tip below
        lda bdy
        bpl bquad_at
        ldx #12                         ; the tip above
        bne bquad_at
bflat   ldx #0                          ; flat: the tip to the right
        lda bdx
        bpl bquad_at
        ldx #4                          ; to the left
bquad_at
        stx bq
        ldx #0
bcorner ldy bq
        inc bq
        lda bquad,y                     ; bit 0 the tip, bit 1 two right, bit 2 two down
        pha
        and #2
        sta c_tmp
        pla
        pha
        and #4
        lsr a
        sta c_tmp + 1
        pla
        and #1
        clc
        adc bbase
        tay
        lda scrxlo,y
        clc
        adc c_tmp
        sta scrxlo + QSLOT,x
        lda scrxhi,y
        adc #0
        sta scrxhi + QSLOT,x
        lda scrylo,y
        clc
        adc c_tmp + 1
        sta scrylo + QSLOT,x
        lda scryhi,y
        adc #0
        sta scryhi + QSLOT,x
        inx
        cpx #4
        bne bcorner
        lda pidtab + SH_BARREL
        sta tpat
        ldx #3
-       txa
        clc
        adc #QSLOT
        sta face_index,x
        dex
        bpl -
        jmp tri_face

bquad   .byte 0, 1, 5, 4,  1, 0, 4, 5,  0, 2, 3, 1,  1, 3, 2, 0

bside   .byte 0
bbase   .byte 0
bdx     .byte 0
bdy     .byte 0
bq      .byte 0
