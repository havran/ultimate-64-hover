; The craft's steering, rotation, light and the ground under it: shared by craft.asm (lander) and
; mega/land.asm. ref/lander_ship.py is the spec.

; ------------------------------------------------------------ steering
craft_steer
        lda joyval
.if FLY
        and #15                 ; fire is the engine, it does not mask a direction
.else
        and #31
.fi
        tax
        lda c_dir,x
        cmp #$ff
        beq cslevel             ; no direction: keep the heading, level out
        sec
        sbc c_yaw
        beq csnose
        cmp #129
        bcs csccw
        cmp #C_YSTEP
        bcc +
        lda #C_YSTEP
+       clc
        adc c_yaw
        sta c_yaw
        jmp csnose
csccw   eor #$ff                ; 256 - difference
        clc
        adc #1
        cmp #C_YSTEP
        bcc +
        lda #C_YSTEP
+       sta c_tmp
        lda c_yaw
        sec
        sbc c_tmp
        sta c_yaw
csnose  lda c_tilt
        cmp #C_TILTMAX
        bcs +
        adc #C_TSTEP
        sta c_tilt
+       rts
cslevel lda c_tilt
        beq +
        sec
        sbc #C_TSTEP
        sta c_tilt
+       rts

; ------------------------------------------------------------ rotation
; signed A * Y >> 7 -> A
mul7    jsr smul
        lda prod
        asl a
        lda prod+1
        rol a
        rts

; product of a patched matrix element m and the biased value v in Y -> \1:
; negsq[m + v + 255] - negsq[v - m + 255] = ((m + v)^2 - (v - m)^2) / 4
cterm   .macro
        sec
sl      lda negsqlo,y
dl      sbc negsqlo,y
        sta \1
sh      lda negsqhi,y
dh      sbc negsqhi,y
        sta \1+1
        .endm

; low byte of (c_r0 >> 7) -> A
cshift7 .macro
        lda c_r0
        asl a
        lda c_r0+1
        rol a
        .endm

caddr1  .macro
        clc
        lda c_r0
        adc c_r1
        sta c_r0
        lda c_r0+1
        adc c_r1+1
        sta c_r0+1
        .endm

craft_matrix
        ldy c_tilt
        lda sintab,y
        sta c_st
        eor #$ff
        clc
        adc #1
        sta c_tmp               ; -sin tilt
        lda sintab+64,y         ; tilt is small: no wrap
        sta c_ct
        lda c_yaw
        tay
        lda sintab,y
        sta c_sy
        tya
        clc
        adc #64
        tay
        lda sintab,y
        sta c_cy
        lda #127
        ldy c_tmp
        jsr mul7
        sta c_z1                ; nose down: column 1 is (0, y1, z1) ...
        lda #127
        ldy c_ct
        jsr mul7
        sta m_y1
        sta c_z2                ; ... column 2 is (0, y2, z2)
        lda #127
        ldy c_st
        jsr mul7
        sta m_y2
        lda #127                ; turn: (x, z) -> (x cos + z sin, z cos - x sin)
        ldy c_cy
        jsr mul7
        sta m_x0
        lda c_sy
        eor #$ff
        clc
        adc #1
        tay
        lda #127
        jsr mul7
        sta m_z0
        lda c_z1
        ldy c_sy
        jsr mul7
        sta m_x1
        lda c_z1
        ldy c_cy
        jsr mul7
        sta m_z1
        lda c_z2
        ldy c_sy
        jsr mul7
        sta m_x2
        lda c_z2
        ldy c_cy
        jsr mul7
        sta m_z2
        rts

; all vertices (model and shadow outline) rotated into c_rx, c_ry, c_rz. With CRAFT_ONE also
; craft_point: the vertex X alone.
.weak
CRAFT_ONE = 0
.endweak
.if CRAFT_ONE
craft_point
        txa
        sec
        sbc #1
        sta cstop + 1
        bcs cpatches            ; (the flag of X >= 1; point 0 is not asked for)
craft_rotate
        lda #$ff
        sta cstop + 1
        ldx #C_NALL - 1
cpatches
.else
craft_rotate
.fi
; write the matrix elements (signed bytes) into the four table reads of their terms; X is kept
        .cerror m_z2 - m_x0 != 7, "the matrix is not in the order of cterms"
        ldy #7
cploop  sty c_va
        lda ctermlo,y
        sta c_gptr
        lda ctermhi,y
        sta c_gptr + 1
        lda m_x0,y
        eor #$7f                ; 127 - m = 255 - (m + 128)
        ldy #cx0.dl - cx0.sl + 1
        sta (c_gptr),y
        ldy #cx0.dh - cx0.sl + 1
        sta (c_gptr),y
        eor #$ff                ; m + 128
        sec
        sbc #1                  ; ... less 1, at least 0 (no element is -128)
        ldy #1
        sta (c_gptr),y
        ldy #cx0.sh - cx0.sl + 1
        sta (c_gptr),y
        ldy c_va
        dey
        bpl cploop
.if !CRAFT_ONE
        ldx #C_NALL - 1
.fi
crot    ldy c_bx,x
cx0     #cterm c_r0
        ldy c_by,x
cx1     #cterm c_r1
        #caddr1
        ldy c_bz,x
cx2     #cterm c_r1
        #caddr1
        #cshift7
        sta c_rx,x
        ldy c_by,x              ; row y has no x term
cy1     #cterm c_r0
        ldy c_bz,x
cy2     #cterm c_r1
        #caddr1
        #cshift7
        sta c_ry,x
        ldy c_bx,x
cz0     #cterm c_r0
        ldy c_by,x
cz1     #cterm c_r1
        #caddr1
        ldy c_bz,x
cz2     #cterm c_r1
        #caddr1
        #cshift7
        sta c_rz,x
        dex
.if CRAFT_ONE
cstop   cpx #$ff
        beq +
.else
        bmi +
.fi
        jmp crot
+       rts

cterms  = (cx0.sl, cx1.sl, cx2.sl, cy1.sl, cy2.sl, cz0.sl, cz1.sl, cz2.sl)
ctermlo .byte <cterms
ctermhi .byte >cterms

; (A, Y, X) . c_dot -> A = low byte of the sum >> 7
cdot    sta c_va
        sty c_vb
        stx c_vc
        ldy c_dot
        jsr smul
        lda prod
        sta c_r0
        lda prod+1
        sta c_r0+1
        lda c_vb
        ldy c_dot+1
        jsr smul
        jsr cdotadd
        lda c_vc
        ldy c_dot+2
        jsr smul
        jsr cdotadd
        #cshift7
        rts
cdotadd clc
        lda c_r0
        adc prod
        sta c_r0
        lda c_r0+1
        adc prod+1
        sta c_r0+1
        rts

; light direction in model space: the matrix columns . light
craft_light
        lda #<C_LIGHTX
        sta c_dot
        lda #<C_LIGHTY
        sta c_dot+1
        lda #<C_LIGHTZ
        sta c_dot+2
        lda m_x0
        ldy #0
        ldx m_z0
        jsr cdot
        sta c_light
        lda m_x1
        ldy m_y1
        ldx m_z1
        jsr cdot
        sta c_light+1
        lda m_x2
        ldy m_y2
        ldx m_z2
        jsr cdot
        sta c_light+2
        rts

; ------------------------------------------------------------ ground
; A = x + fx + 64, Y = z - ZNEAR + fz (camera coordinates) -> A = height (bilinear)
ground  sta c_gu
        sty c_gt
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc camtx
        sec
        sbc #2
        and #MAPMASK
        sta c_gix
        lda c_gu
        and #31
        sta c_gfx
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc camtz
        and #MAPMASK
        sta c_giz
ground_go
        jsr grow
        sta c_front
        inc c_giz
        lda c_giz
        and #MAPMASK
        sta c_giz
        jsr grow
        sta c_h1
        lda c_front
        sta c_h0
        lda c_gt
        and #31
        tay
        jmp glerp

; one row of the height map at c_giz, between columns c_gix and c_gix + 1
grow    ldx c_giz
        lda maprowlo,x
        sta c_gptr
        lda maprowhi,x
        clc
        adc #>HMAP
        sta c_gptr+1
        ldy c_gix
        lda (c_gptr),y
        sta c_h0
        iny
        tya
        and #MAPMASK
        tay
        lda (c_gptr),y
        sta c_h1
        ldy c_gfx

; c_h0 + (c_h1 - c_h0) * Y / 32, rounded towards c_h0 -> A
glerp   lda c_h1
        sec
        sbc c_h0
        bcs gup
        eor #$ff
        adc #1                  ; carry is clear after the borrow
        jsr gscale
        eor #$ff
        sec
        adc c_h0
        rts
gup     jsr gscale
        clc
        adc c_h0
        rts

; A * Y >> 5 -> A
gscale  jsr umul
        .rept 3
        asl prod
        rol prod+1
        .endrept
        lda prod+1
        rts

