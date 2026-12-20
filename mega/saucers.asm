; The saucers: spinning over the land, climbing and sinking (spec: saucers() in mega/ref_land.py).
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
        jsr sc_dead             ; shot down: only the one bursting is drawn
        ldy #0                  ; (not bursting)
        bcc +
        jsr sc_boomy
        bcc sc_next
+       sty sc_boom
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
+       jsr sc_size
        jsr sc_alt_phase
        lda sc_boom             ; imploding: pulled in, halved (age >> 1) times
        beq +
        sec
        sbc #1
        lsr a
+       sta sc_shr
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

        lda fogget + 1          ; the faces and the sparks in the row's fog
        sta ofog + 1
        lda fogget + 2
        sta ofog + 2
        lda sc_boom             ; past the implosion: sparks
        cmp #IMP_T + 1
        bcc +
        jmp sc_sparks
+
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
        jsr sc_sh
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
        jsr sc_sh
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
        jsr sc_sh
        sta sc_dx
sc_pr   jsr sc_proj
        inc sc_s
        lda sc_s
        cmp #14
        beq +
        jmp sc_vert
+

        lda sc_m                ; a big one has half the differences: they would not fit a byte
        cmp #2
        ror a
        sta ohalf
        lda sc_boom             ; no shadow under an implosion
        bne +
        jsr sc_shadow
+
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
        ldy sc_boom
        beq +
        txa                     ; imploding: white and light grey
        and #1
        tax
        lda imp_col,x
+       jsr ocolour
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

; The height over the ground -> A (saucer_hover() in the reference): smoothly from one random height to the
; next, each taking 256 / (5 - m) ticks, then scaled to the size's range.
sc_hover
        lda sc_h                ; t = ticks * (5 - m) + hash; the heights: the noise at (t >> 8) + hash and the next
        sta sc_u
        sta sc_v
        ldx sc_m
-       clc
        lda sc_u
        adc spin
        sta sc_u
        lda sc_v
        adc spinh
        sta sc_v
        inx
        cpx #5
        bne -
        tay
        jsr sc_level
        sta sc_w
        iny
        jsr sc_level
        sec
        sbc sc_w
        php                     ; carry: up
        bcs +
        eor #$ff
        adc #1
+       sta sc_t
        lda sc_u                ; the way gone, 0 .. 255: half a turn of the sine
        lsr a
        clc
        adc #192
        tay
        lda sintab,y
        eor #$80
        tay
        lda sc_t
        jsr umul
        lda sc_w
        plp
        bcs +
        sbc prod + 1            ; (the carry is clear: one more)
        clc
        adc #1
        jmp ++
+       clc
        adc prod + 1
+       ldx sc_m
        ldy sc_rises - 1,x
        jsr umul
        lda prod + 1
        clc
        adc sc_lows - 1,x
        rts
; the random height Y, 0 .. 255: in the lower half and in the upper in turn
sc_level
        lda noisetab,y
        pha
        tya
        lsr a
        pla
        ror a
        rts
sc_lows  .byte SC_LOW1, SC_LOW2, SC_LOW3
sc_rises .byte SC_RISE1, SC_RISE2, SC_RISE3

; ------------------------------------------------------------ pieces that live in engine.asm's holes
        .section sc_hole_b
sc_alt_phase
        jsr sc_hover            ; its height: over the ground
        clc
        adc sc_ground
        sta sc_alt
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
        lda #0
        sbc sc_sign             ; (|x|'s high byte)
+       beq +
        lda #255                ; beyond a byte (a spark's end): 255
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

        .section sc_hole_a
        .include "land_sc.inc"
        .send sc_hole_a

; C set if the saucer shot down here is the one bursting; then Y = its age + 1, for sc_boom
sc_boomy
        lda ex_t
        beq sc_nob
        lda sc_hit              ; (looking for a crash: no)
        bne sc_nob
        lda sc_bxm
        cmp ex_bx
        bne sc_nob
        lda sc_bz
        cmp ex_bz
        bne sc_nob
        lda #BOOM_T + 1
        sec
        sbc ex_t
        tay
        sec
        rts
sc_nob  clc
        rts

; a saucer shot down: it bursts (sc_hurt, lowcode.asm); the bar shows the new score
sc_boom_set
        inc m_dirty
        lda #BOOM_T
        sta ex_t
        lda sc_bxm
        sta ex_bx
        lda sc_bz
        sta ex_bz
        rts

        .include "land_boom.inc"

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

        .section sc_tri         ; (in the drawing's RAM under the I/O: only called with $01 = $34)
; A >> sc_shr, signed, and its flags (an imploding saucer's offsets, the imploding craft's points; X kept)
sc_sh   stx sc_v
        ldx sc_shr
        beq +
-       cmp #$80
        ror a
        dex
        bne -
+       ldx sc_v
        cmp #0
        rts
        .send sc_tri

; ------------------------------------------------------------ sparks (spec: saucer_sparks(),
; craft_sparks() in mega/ref_land.py)
; the sparks of a saucer shot down, A its age + 1 (past the implosion; carry set)
sc_sparks
        sbc #IMP_T + 1
        jsr sp_age
        jsr ocolour             ; in the row's fog
        lda #SC_SPARK_R0
        ldx #SC_SPARK_LEN
        jsr sp_radii
        ldx #15                 ; (sixteen)
scsp    stx sp_i
        lda sc_h                ; its hash turns them
        jsr sp_angle
        lda sp_r1
        ldx #0
        jsr sc_spt
        lda sp_r2
        ldx #1
        jsr sc_spt
        ldy #OSLOT
        jsr bline
        ldx sp_i
        dex
        bpl scsp
        rts

; a saucer's spark's end: A its distance, times the size; X its point (OSLOT + X)
sc_spt  jsr sc_scale
        sta c_rc
        stx sc_s
        lda sp_a
        clc
        adc #64
        tay
        jsr sp_sin
        sta sc_dx
        lda #0                  ; across the view, at the saucer's depth
        sta sc_dz
        ldy sp_a                ; up or down: half as far
        jsr sp_sin
        cmp #$80
        ror a
        clc
        adc sc_alt
        sta sc_hv
        jmp sc_proj

; the crashed craft, A = f_timer (from draw.asm; back to its dcrow): the crash's own picture shows the
; craft, then it implodes, then it sparks
craft_boom
        eor #$ff                ; the age: F_CRASH - 1 - timer
        clc
        adc #F_CRASH
        cmp #$ff
        bne +
        lda #0                  ; (-1: the crash's own picture)
        beq cb_craft
+       cmp #IMP_T
        bcs cb_sparks
        lsr a
cb_craft
        sta sc_shr
        jsr draw_pulled         ; (land.asm: draw_craft with its points halved sc_shr times)
        jmp dcrow
cb_sparks
        cmp #BOOM_T
        bcs cb_out
        sbc #IMP_T - 1          ; (carry clear) the sparks' age
        jsr sp_age
        tax
        lda pidtab,x            ; (no fog on the craft)
        sta tpat
        jsr craft_centre
        lda #CR_SPARK_R0
        ldx #CR_SPARK_LEN
        jsr sp_radii
        ldx #15                 ; (sixteen)
crsp    stx sp_i
        lda #0
        jsr sp_angle
        lda sp_r1
        ldx #NCRAFT
        jsr cr_spt
        lda sp_r2
        ldx #NCRAFT + 1
        jsr cr_spt
        ldy #NCRAFT
        jsr bline
        ldx sp_i
        dex
        bpl crsp
cb_out  jmp dcrow

; fs_cy = the screen line of the craft's centre (its points' y with no offset)
craft_centre
        lda c_rb2
        ldy #C_RECIP0
        jsr umul
        lda prod + 1
        clc
        adc c_yoff
        adc #SCR_CY             ; (no carry: at most 223)
        sta fs_cy
        rts

; a craft's spark's end on the screen: A its distance across (half that up and down), X its point
cr_spt  sta c_rc
        stx sp_slot
        lda sp_a
        clc
        adc #64
        tay
        jsr fs_sin              ; x
        ldx sp_slot
        jsr put_x
        ldy sp_a
        jsr fs_sin              ; y: half
        lsr a
        clc
        bit c_cx
        bpl +
        eor #$ff                ; the centre's less it
        sec
+       adc fs_cy
        ldx sp_slot
        sta scrylo,x
        lda #0
        sta scryhi,x
        rts

        .section sc_hole_d
; the sparks' age A: sp_s; A = their colour
sp_age  sta sp_s
        lsr a
        lsr a
        tax
        lda sp_col,x
        rts

; sp_r1, sp_r2 = R0 + s and that + LEN - s / 2 (A = R0, X = LEN)
sp_radii
        sta sp_r1
        stx sp_r2
        lda sp_s
        clc
        adc sp_r1
        sta sp_r1
        lda sp_s
        lsr a
        eor #$ff
        sec
        adc sp_r2
        clc
        adc sp_r1
        sta sp_r2
        rts

; spark sp_i, A the seed: sp_a = 16 i + the low four bits of the noise of seed + i
sp_angle
        clc
        adc sp_i
        tay
        lda noisetab,y
        and #15
        sta sp_a
        lda sp_i
        asl a
        asl a
        asl a
        asl a
        clc
        adc sp_a
        sta sp_a
        rts
        .send sc_hole_d

; A = sin(Y) * c_rc >> 7 (|sin| times it, with sin's sign)
sp_sin  jsr fs_sin
        bit c_cx
        bpl +
        eor #$ff
        clc
        adc #1
+       rts

; A = |sin(Y)| * c_rc >> 7, c_cx its sign
fs_sin  lda sintab,y
        sta c_cx
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda prod
        asl a
        lda prod + 1
        rol a
        rts

; variables: in page 2 after world.asm's STAGE ($02a0 .. $02bf), which needs no image
SCV     = $02c0
        .cerror SCV + 51 > $0300, "the saucers' variables do not fit"
BOOMV   = DEMOV + 6                     ; (page 2, behind the demo's and WARM)
ex_t    = BOOMV                         ; a saucer shot down bursts: ticks left (0: none) ...
ex_bx   = BOOMV + 1                     ; ... its block
ex_bz   = BOOMV + 2
sc_boom = BOOMV + 3                     ; drawing a burst: its age + 1, else 0
sc_shr  = BOOMV + 4                     ; an imploding saucer's or craft's halvings (draw_craft: 0)
; the sparks: saucer temporaries that a saucer's sparks or the craft's do not need
sp_i    = sc_f                          ; the spark
sp_s    = sc_u                          ; their age
sp_a    = sc_w                          ; its angle
sp_r1   = sc_ph                         ; twice the distances of its ends
sp_r2   = sc_c
sp_slot = sc_hv                         ; (the craft's) the point
fs_cy   = sc_ground                     ; (the craft's) the line of its centre
spinh   = BOOMV + 6                     ; spin's high byte
        .cerror BOOMV + 7 > $0300, "the burst's variables do not fit page 2"
spin    = SCV                   ; ticks of the world (high byte: spinh): the saucers' turn and height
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
