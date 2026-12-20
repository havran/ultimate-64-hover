; The guns, the part that stays with the code: the buttons and the barrels on the craft's model
; (spec: barrel() in mega/ref_land.py). The shots themselves are in shots.asm.
;
;   buttons   joyval: the joystick turns and tilts, its button is the engine, a second one fires the guns
;   barrels   into the rows' lists ($01 = $34); A = 0 the ones behind the craft, $80 before it

QSLOT   = NCRAFT + C_NVERT              ; four screen points behind the craft's: a barrel's corners

; A second button pulls the SID's POT X or POT Y to +5 V: it reads about 0, else 255. Port A's bits 7 and 6
; connect the POTs of port 2 and of port 1 (a mouse there must not shoot). After they change, as while the
; keyboard is read, both registers read 0 until the SID has measured anew, up to 10 raster lines (measured,
; real Ultimate 64-II). So this is called once a picture, before its first tick reads the keyboard: port A
; has been at rest since the picture before.
pots    lda $d419
        and $d41a
        sta second
        rts
second  .byte $ff

; The keys, one for each bit of joyval, in the order of the bits: up W, down S, left A, right D, the engine
; "=", the guns RETURN, and SPACE (bit 6: only the demo asks for it). kcol: what to write to $dc00 to
; select the key's column, keyrow: its row's bit. The keyboard and the joystick are one input: a line low
; in either is a bit set.
buttons ldx #6
-       lda kcol,x
        sta $dc00
        lda $dc01
        and keyrow,x
        cmp #1                          ; carry: the key is up
        rol c_tmp                       ; the keys up, bit 0 the last (W)
        dex
        bpl -
; the joystick joins the keys; the bits of joyval: 0 up, 1 down, 2 left, 3 right, 4 the engine (the button
; or "="), 5 the guns (a second button or RETURN), 6 SPACE (nothing but the demo uses it). Port A rests at
; $bf: the lines of the joystick high, for it pulls them low, and the POTs of port 2 connected (see pots)
        lda #$bf
        sta $dc00
        lda second              ; bit 7 low: a second button, as bit 5
        lsr a
        lsr a
        ora #$df                ; as bit 5
        and $dc00               ; (its bit 5 is high)
        ora #$c0
        and c_tmp
        and joyinj
        eor #$ff
        and #$7f
        sta joyval
        jmp demo_in             ; (lowcode.asm) the demo's tape may give it instead
kcol    .byte $fd, $fd, $fd, $fb, $bf, $fe, $7f
keyrow  .byte $02, $20, $04, $04, $20, $02, $10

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
        tay
        lda pidtab + SH_BARREL
        sta tpat
; a line two pixels thick from point Y to point Y + 1 in the pattern tpat (spec: barrel() in ref_land.py)
bline   sty bbase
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
