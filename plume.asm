; Exhaust particles of the flying craft (FLY=1): dots flying out of the underside,
; drawn into sprites 4 to 7 behind the craft. ref/lander_plume.py is the spec.
;
; plume_init   once: sprite pointers and registers, the first empty plume
; plume_clear  new start: all particles gone
; plume_step   every frame from fly_step, with f_emit, f_vyb and f_exv set
; plume_draw   every frame after craft_draw: the back buffer's sprite data

PLUMEDATA = $0500               ; in the VIC bank: $4500 / $c500
PLUMEPTR  = PLUMEDATA / 64

pt      = $96
pxx     = $97
pn      = $98
pcolv   = $99

plume_init
        jsr plume_clear
        lda #0
        tax
-       sta $4000 + PLUMEDATA,x
        sta $c000 + PLUMEDATA,x
        inx
        bne -
        ldx #3
-       txa
        clc
        adc #PLUMEPTR
        sta $43fc,x
        sta $c3fc,x
        dex
        bpl -
.if !TEST
        lda #<C_SPRITE_X
        sta $d008
        sta $d00c
        lda #<(C_SPRITE_X + 24)
        sta $d00a
        sta $d00e
        lda #C_SPRITE_Y + PL_DY
        sta $d009
        sta $d00b
        lda #C_SPRITE_Y + PL_DY + 21
        sta $d00d
        sta $d00f
        lda #$ff
        sta $d015
        sta $d01c
        lda #PL_IND
        ldx #3
-       sta $d02b,x
        dex
        bpl -
.fi
        rts

plume_clear
        lda #PL_SEED
        sta pl_rng
        lda #0
        ldx #PL_NP - 1
-       sta pl_age,x
        dex
        bpl -
        rts

plume_step
        ldx #PL_NP - 1
plmove   lda pl_age,x
        beq plnext
        clc
        adc #1
        cmp #PL_LIFE + 1
        bcs plkill
        sta pl_age,x
        lda pl_x,x
        clc
        adc pl_vx,x
        cmp #2 * 24
        bcs plkill
        sta pl_x,x
        lda pl_y,x
        clc
        adc pl_vy,x
        cmp #2 * 42
        bcs plkill
        sta pl_y,x
        bcc plnext
plkill   lda #0
        sta pl_age,x
plnext   dex
        bpl plmove
        lda f_emit
        beq pldone
        sta pn
        ldx #0
plfind   lda pl_age,x
        bne plskip
        lda pl_rng              ; next random number
        lsr a
        bcc +
        eor #$b8
+       sta pl_rng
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
        lda #PL_EX2
        sta pl_x,x
        lda #PL_EY2
        sta pl_y,x
        lda #1
        sta pl_age,x
        dec pn
        beq pldone
plskip   inx
        cpx #PL_NP
        bcc plfind
pldone   rts

plume_draw
        lda #<PLUMEDATA
        sta c_ptr
        lda backhi
        and #$80
        ora #$40 + >PLUMEDATA
        sta c_ptr+1
        ldy #0
        tya
-       sta (c_ptr),y
        iny
        bne -
        ldx #0
pldraw   lda pl_age,x
        beq pldnext
        stx pn                  ; particle index kept in pn
        tay
        lda p_agecol,y
        asl a
        asl a
        sta pcolv               ; colour * 4
        lda pl_y,x
        lsr a
        tay
        lda c_rowofs,y
        sta pt
        lda pl_x,x
        lsr a
        sta pxx
        lsr a
        lsr a
        tay
        lda c_colofs,y
        clc
        adc pt
        sta pt                  ; byte of the canvas
        lda pxx
        and #3
        sta pxx                 ; pixel in the byte
        tay
        lda pcolv
        clc
        adc pxx
        sta pcolv
        ldy pt
        lda (c_ptr),y
        ldx pxx
        and p_msk,x
        ldx pcolv
        ora p_pix,x
        sta (c_ptr),y
        ldx pn
pldnext  inx
        cpx #PL_NP
        bcc pldraw
.if OCCLUDE
        jmp apply_plume
.else
        rts
.fi

pl_x    .fill PL_NP
pl_y    .fill PL_NP
pl_vx   .fill PL_NP
pl_vy   .fill PL_NP
pl_age  .fill PL_NP
pl_rng  .byte 0
f_emit  .byte 0                 ; particles to throw out this frame
f_vyb   .byte 0                 ; their speed down, half pixels a frame
f_exv   .byte 0                 ; and sideways
p_jx    .byte 0, 1, 255, 0
