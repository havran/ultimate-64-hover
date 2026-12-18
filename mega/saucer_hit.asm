; The saucers are solid and can be shot down (spec: saucer_probe() in mega/ref_land.py).
;
;   saucer_hit   fly_contact, after obj_floor: the craft in a saucer's box lifts f_floor over it: a crash
;   sc_shot      shots_step, for a shot above the ground: in a saucer's box it is gone and the saucer hit
;
; Both probe the saucers the way the drawing finds them: saucer_row for every row of tiles, with sc_hit
; set, hands each saucer to sc_test. A probe is a slot of the shot arrays (the craft's is SHOT_N): the
; tile and the place in it, 1/256, along x and z, and the height. A box is 16 m to each side of a
; saucer's middle, 9 m up and down (m = its size), the tiles compared as bytes.

SC_REACH_Y = SC_REACH

saucer_hit
        lda camx                ; the craft as a shot: x ...
        sta sh_xl + SHOT_N
        lda camx + 1
        sta sh_xh + SHOT_N
        lda ofz                 ; ... z: the tile row under it and the place in it
        asl a
        asl a
        asl a
        sta sh_zl + SHOT_N
        lda oz
        sta sh_zh + SHOT_N
        lda f_alt + 1
        sta sh_ah + SHOT_N
        ldx #SHOT_N

; the probe in slot X
sc_scan stx sc_sx
        lda #1
        sta sc_hit
        lda #0
        sta krow
-       jsr saucer_row
        inc krow
        lda krow
        cmp #TILESZ
        bne -
        lda #0
        sta sc_hit
        rts

        .section sc_hole_d
; a shot, X: the saucers in the way; then on to the next shot
sc_shot jsr sc_scan
        ldx sc_sx
        jmp gnext
        .send sc_hole_d

; sc_draw hands over the saucer on column sc_c of row krow
sc_test lda sc_hit
        cmp #2
        bcs sc_out              ; one is hit already
        jsr sc_alt_phase
        jsr sc_size
        ldx sc_sx
        lda sh_xl,x             ; along x: the place in the tile in 1/32, then the tiles
        lsr a
        lsr a
        lsr a
        sta sc_w
        lda sc_tx
        sec
        sbc sh_xh,x
        jsr sc_d
        bcc sc_out
        lda sh_zl,x             ; along z
        lsr a
        lsr a
        lsr a
        sta sc_w
        lda sc_oz
        sec
        sbc sh_zh,x
        jsr sc_d
        bcc sc_out
        lda sh_ah,x             ; in height
        sec
        sbc sc_alt
        ldy #SC_REACH
        jsr sc_ax
        bcc sc_out
        lda #2                  ; hit
        sta sc_hit
        cpx #SHOT_N
        bne +
        lda f_alt + 1           ; the craft: the floor is just over it
        clc
        adc #1
        sta f_floor
        rts
+       lda #0                  ; a shot: gone, and the saucer has one more
        sta sh_life,x
        jsr sc_hurt
sc_out  rts

; A = the saucer's tile less the probe's (a byte), sc_w = the place of the probe in its tile (1/32)
; -> carry set if the saucer's middle is no more than 16 m away
sc_d    clc
        adc #1
        cmp #3
        bcc +
        clc
        rts
+       .rept 5
        asl a
        .endrept
        sec
        sbc #TILE / 2
        sec
        sbc sc_w
        ldy #16
; A = a signed distance, Y = the reach of a size 1 -> carry set if |A| <= Y * m
sc_ax   ora #0
        bpl +
        eor #$ff
        clc
        adc #1
+       sta sc_t
        tya
        jsr sc_scale
        cmp sc_t
        rts

; ------------------------------------------------------------ the damage
        .section sc_tri         ; (in the drawing's RAM under the I/O: only called with $01 = $34)
; the table's place of the block (sc_bxm, sc_bz) -> X; Z set if its entry is the block's own
sd_idx  lda sc_bxm
        eor sc_bz
        and #7
        tax
        lda sd_b,x
        cmp sc_bz
        bne +
        lda sd_a,x
        and #63
        cmp sc_bxm
+       rts
        .send sc_tri

        .section sc_hole_d
; carry set if the saucer being looked at has had three hits
sc_dead jsr sd_idx
        bne +
        lda sd_a,x
        cmp #$c0
        rts
+       clc
        rts
        .send sc_hole_d

; one more hit (an entry that is another block's goes)
sc_hurt jsr sd_idx
        beq +
        lda sc_bz
        sta sd_b,x
        lda sc_bxm
        sta sd_a,x
+       lda sd_a,x
        clc
        adc #$40
        sta sd_a,x
        rts

; ------------------------------------------------------------ the crash's explosion (plume.asm)
; the first ticks of a crash throw out particles in every direction (f_exv = $80 says so)
crash_burst
        lda f_timer
        cmp #F_CRASH - 3
        bcc +
        lda #EXPLODE_EMIT
        sta f_emit
        lda #$80
        sta f_exv
+       rts

; the velocity of the particle X from the random number: -3 .. 4 half pixels a tick each way
pl_burst
        lda pl_rng
        and #7
        sec
        sbc #3
        sta pl_vx,x
        lda pl_rng
        lsr a
        lsr a
        lsr a
        and #7
        sec
        sbc #3
        sta pl_vy,x
        rts

