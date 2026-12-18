; The saucers: stationary, spinning, hovering over the land (spec: saucers() in mega/ref_land.py).
;
;   saucer_row   after the tiles of row krow: the saucers whose tile lies in it (part of draw_land)
;
; Runs with $01 = $34 (the height window lies under the I/O) and calls tri_face. The world is cut into
; blocks of 8 x 8 tiles; a hash of the block says whether it holds a saucer and on which tile. A
; saucer is a rim of eight points turning about its middle, an apex above it and one below, drawn as
; triangles (those that look at us) after their shadow, a black quad on the ground. Every point goes
; through the perspective alone, with the 1/z of its own depth, as the shots do. It reuses the
; objects' screen points (OSLOT), their turn test (oturns) and their colour with fog (ocolour).

SC_XOR  = $55                   ; the hash is not the objects' for the same block
SC_RX0  = TILESX / 2 * TILE - TILE / 2

saucer_row
        lda krow
        clc
        adc camtz
        sta sc_oz
        lda f_zh
        adc #0
        sta sc_oz + 1
        lsr a                   ; the block row: (oz >> 3), six bits
        lda sc_oz
        ror a
        lsr a
        lsr a
        sta sc_bz
        lda camtx               ; the first column's tile
        sec
        sbc #TILESX / 2
        sta sc_x0
        lda f_xh
        sbc #0
        and #1
        sta sc_x0 + 1
        lsr a                   ; and its block
        lda sc_x0
        ror a
        lsr a
        lsr a
        sta sc_bx
        lda #3                  ; three blocks reach across the view
        sta sc_j
sc_block
        lda sc_bx
        and #63
        sta sc_bxm
        eor #SC_XOR
        tay
        lda noisetab,y
        clc
        adc sc_bz
        tay
        lda noisetab,y
        sta sc_h
        bpl sc_next             ; bit 7: the block holds one
        lsr a                   ; on the tile row (h >> 3) & 7 of the block
        lsr a
        lsr a
        and #7
        sta sc_t
        lda sc_oz
        and #7
        cmp sc_t
        bne sc_next
        lda sc_bxm              ; its tile x = block * 8 + (h & 7), nine bits
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        sta sc_tx + 1
        lda sc_bxm
        asl a
        asl a
        asl a
        sta sc_tx
        lda sc_h
        and #7
        ora sc_tx
        sta sc_tx
        sec                     ; the column in the view: tile x - x0, nine bits
        sbc sc_x0
        sta sc_c
        lda sc_tx + 1
        sbc sc_x0 + 1
        and #1
        bne sc_next
        lda sc_c
        cmp #TILESX
        bcs sc_next
        lda sc_oz               ; the ground there: not over the sea
        and #15
        tax
        lda sc_tx
        and #15
        clc
        adc maprowlo,x
        tax
        lda HWIN,x
        beq sc_next
        sta sc_ground
        jsr sc_dead             ; shot down
        bcs sc_next
        jsr sc_draw
sc_next
        inc sc_bx
        dec sc_j
        beq +
        jmp sc_block
+       rts

; A * 32 -> Y : A
sc_x32  sta sc_t
        lsr a
        lsr a
        lsr a
        tay
        lda sc_t
        asl a
        asl a
        asl a
        asl a
        asl a
        rts

; the saucer on column sc_c of this row, sc_h its hash, sc_ground its tile's height
sc_draw
        lda sc_hit              ; looking for a crash, not drawing: saucer_hit.asm
        beq +
        jmp sc_test
+       jsr sc_alt_phase
        jsr sc_size
        lda sc_c                ; x of its middle: 32 c - (176 + fx)
        jsr sc_x32
        sta sc_rx
        sty sc_rx + 1
        lda fx
        clc
        adc #SC_RX0
        sta sc_t
        lda sc_rx
        sec
        sbc sc_t
        sta sc_rx
        lda sc_rx + 1
        sbc #0
        sta sc_rx + 1
        lda krow                ; the depth of its middle: ZNEAR + 32 krow + 16 - fz
        jsr sc_x32
        clc
        adc #<(ZNEAR + TILE / 2)
        sta sc_zb
        tya
        adc #>(ZNEAR + TILE / 2)
        sta sc_zb + 1
        lda sc_zb
        sec
        sbc fz
        sta sc_zb
        lda sc_zb + 1
        sbc #0
        sta sc_zb + 1

        lda #0                  ; the fourteen points
        sta sc_s
sc_vert ldx sc_s
        lda #0
        sta sc_dx
        sta sc_dz
        lda sv_dh,x
        cmp #$80
        bne +
        lda sc_ground           ; the shadow lies on the ground
        jmp ++
+       jsr sc_scale            ; the apexes, m times as far from the rim
        clc
        adc sc_alt              ; (a negative offset wraps right)
+       sta sc_hv
        lda sv_ang,x
        cmp #$ff
        beq sc_pr               ; an apex: on the axis
        clc
        adc sc_ph
        tay
        lda sintab,y            ; z of the rim point: sin >> 3
        cmp #$80
        ror a
        cmp #$80
        ror a
        cmp #$80
        ror a
        jsr sc_scale            ; the rim, m times as wide
        sta sc_dz
        tya
        clc
        adc #64
        tay
        lda sintab,y            ; x: cos >> 3
        cmp #$80
        ror a
        cmp #$80
        ror a
        cmp #$80
        ror a
        jsr sc_scale
        sta sc_dx
sc_pr   jsr sc_proj
        inc sc_s
        lda sc_s
        cmp #14
        bne sc_vert

        lda fogget + 1          ; the faces, in the row's fog and with no halving of differences
        sta ofog + 1
        lda fogget + 2
        sta ofog + 2
        lda sc_m                ; a big one has half the differences: they would not fit a byte
        cmp #2
        ror a
        sta ohalf
        jsr sc_shadow
        lda #0
        sta sc_f
sc_face lda sc_f
        clc
        adc #OFACES
        tax
        jsr oturns              ; clockwise on the screen: it looks at us
        beq sc_fnext
        ldx sc_f
        lda sc_col,x
        jsr ocolour
        ldx sc_f
        lda oft0 + OFACES,x
        sta face_index
        lda oft1 + OFACES,x
        sta face_index + 1
        lda oft2 + OFACES,x
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
sc_fnext
        inc sc_f
        lda sc_f
        cmp #16
        bne sc_face
        rts

; ------------------------------------------------------------ pieces that live in engine.asm's holes
        .section sc_hole_b
sc_alt_phase
        lda sc_ground           ; its height: the ground and 48 or 64
        clc
        adc #SC_HOVER0
        bit sc_h
        bvc +
        adc #SC_HOVER1 - SC_HOVER0
+       sta sc_alt
        lda spin                ; the phase of the rim
        asl a
        clc
        adc sc_h
        sta sc_ph
        rts
        .send sc_hole_b

        .section sc_hole_c
; sc_m: 1, 2 or 3 by the top bits of the noise of the hash (half, a quarter, a quarter)
sc_size ldy sc_h
        lda noisetab,y
        asl a
        rol a
        rol a
        and #3
        bne +
        lda #1
+       sta sc_m
        rts

; A (signed) times sc_m
sc_scale
        sta sc_u
        stx sc_v                ; (X is the vertex)
        ldx sc_m
        dex
        beq +
-       clc
        adc sc_u
        dex
        bne -
+       ldx sc_v
        rts

sc_shadow
        lda sc_col + 16         ; the shadow
        jsr ocolour
        ldx #3                  ; the points 13, 12, 11, 10
        lda #OSLOT + 10
-       sta face_index,x
        clc
        adc #1
        dex
        bpl -
        jsr tri_face
        rts
        .send sc_hole_c

        .section sc_hole_d
; point sc_s: its offsets sc_dx, sc_dz from the middle and its height sc_hv -> the screen point
sc_proj ldy #0                  ; 1/z of its depth
        lda sc_dz
        bpl +
        dey
+       clc
        adc sc_zb
        sta sc_t
        tya
        adc sc_zb + 1
        clc
        adc #>recipz
        sta sc_rzl + 2
        ldy sc_t
sc_rzl  lda recipz,y            ; (page patched)
        sta sc_r
        ldy #0                  ; x: CX +- (|x| * r >> 7)
        lda sc_dx
        bpl +
        dey
+       clc
        adc sc_rx
        sta sc_t
        tya
        adc sc_rx + 1
        sta sc_sign
        bpl +
        lda #0
        sec
        sbc sc_t
        sta sc_t
+       lda sc_t
        jsr sc_mul
        lda #SCR_CX
        jsr sc_off
        ldx sc_s
        sta scrxlo + OSLOT,x
        tya
        sta scrxhi + OSLOT,x
        lda c_camh              ; y: CY +- (|camh - h| * r >> 7)
        sec
        sbc sc_hv
        ldy #0
        bcs +
        eor #$ff
        clc
        adc #1
        dey
+       sty sc_sign
        jsr sc_mul
        lda #SCR_CY
        jsr sc_off
        ldx sc_s
        sta scrylo + OSLOT,x
        tya
        sta scryhi + OSLOT,x
        rts

; A * r >> 7 -> sc_hi : prod + 1 (nine bits)
sc_mul  ldy sc_r
        jsr umul
        asl prod
        rol prod + 1
        lda #0
        rol a
        sta sc_hi
        rts

; A +- (sc_hi : prod + 1), the sign by bit 7 of sc_sign -> Y : A (sixteen bits; A is below 256)
sc_off  ldy sc_hi
        bit sc_sign
        bmi sc_neg
        clc
        adc prod + 1
        bcc sc_done
        iny
sc_done rts
sc_neg  sec
        sbc prod + 1
        pha
        lda #0
        sbc sc_hi
        tay
        pla
        rts
        .send sc_hole_d

        .section sc_hole_a
        .include "land_sc.inc"
        .send sc_hole_a

; variables: in page 2 after world.asm's STAGE ($02a0 .. $02bf), which needs no image
SCV     = $02c0
        .cerror SCV + 51 > $0300, "the saucers' variables do not fit"
spin    = SCV                   ; ticks of the world, wrapping: the saucers' turn
sc_oz   = SCV + 1               ; words
sc_x0   = SCV + 3
sc_tx   = SCV + 5
sc_rx   = SCV + 7
sc_zb   = SCV + 9
sc_bz   = SCV + 11
sc_bx   = SCV + 12
sc_bxm  = SCV + 13
sc_j    = SCV + 14
sc_h    = SCV + 15
sc_t    = SCV + 16
sc_c    = SCV + 17
sc_ground = SCV + 18
sc_alt  = SCV + 19
sc_ph   = SCV + 20
sc_s    = SCV + 21
sc_dx   = SCV + 22
sc_dz   = SCV + 23
sc_hv   = SCV + 24
sc_r    = SCV + 25
sc_sign = SCV + 26
sc_hi   = SCV + 27
sc_f    = SCV + 28
sc_m    = SCV + 29
sc_u    = SCV + 30
sc_v    = SCV + 31
sc_hit  = SCV + 32
sc_w    = SCV + 33
sc_sx   = SCV + 34
sd_a    = SCV + 35              ; the saucers hit: bx | hits << 6 ...
sd_b    = SCV + 43              ; ... and bz, by (bx ^ bz) & 7
