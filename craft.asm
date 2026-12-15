; The player's craft (CRAFT=1): rotated and drawn at run time into four multicolor
; sprites (2 x 2, a canvas of 24 x 42 sprite pixels) in the back buffer's VIC bank,
; and its shadow as a black quad in the bitmap. ref/lander_ship.py is the spec.
;
; craft_init    once
; craft_steer   after camera_move: heading and tilt follow the joystick
; craft_setup   in draw_land before the corners (needs camtx, fx, camtz, fz):
;               rotation, camera height (c_camh), shadow points
; draw_shadow   from the tile loop after row c_srow
; craft_draw    after draw_land: the sprites of the back buffer

; ------------------------------------------------------------ zero page ($cd-$ff)
c_r0    = $cd           ; 2 bytes: running sum of a dot product
c_r1    = $cf           ; 2 bytes: next term
c_yaw   = $d1
c_tilt  = $d2
c_camh  = $d3           ; camera height used for drawing
c_srow  = $d4           ; tile row after which the shadow is drawn
c_ptr   = $d5           ; 2 bytes: sprite data of the back buffer
c_i     = $d7
c_tmp   = $d8           ; 2 bytes
c_tri   = $da           ; 8 bytes: x0,y0, x1,y1, x2,y2, x0,y0
c_pat   = $e2
c_top   = $e3           ; edge: upper end, lower end
c_botx  = $e4
c_boty  = $e5
c_slo   = $e6           ; 2 bytes: slope 8.8
c_acc   = $e8           ; 2 bytes
c_dy    = $ea
c_ymax  = $eb
c_base  = $ec
c_mask  = $ed
c_rm    = $ee
c_cr    = $ef
c_gu    = $f0           ; ground: biased x, z - ZNEAR
c_gt    = $f1
c_gix   = $f2
c_giz   = $f3
c_gfx   = $f4
c_h0    = $f5
c_h1    = $f6
c_front = $f7
c_gptr  = $f8           ; 2 bytes
c_zmin  = $fa
c_cx    = $fb
c_z8    = $fc
c_rc    = $fd

SPRDATA = $0400                 ; in the VIC bank: $4400 / $c400
SPRPTR  = SPRDATA / 64
C_SPRITE_Y = 50 + 2 * SCR_CY + C_CENTRE - C_CVY
        .cerror SCR_CY < 0, "the craft code assumes a projection centre on the screen"

; ------------------------------------------------------------ setup
craft_init
        lda #C_BELOW2           ; the view of the craft (fly.asm changes it)
        sta c_rb2
        lda #C_VOFF0
        sta c_voff
        lda #0
        sta c_yaw
        sta c_tilt
        tax
-       sta $4000 + SPRDATA,x
        sta $c000 + SPRDATA,x
        inx
        bne -
        ldx #3
-       txa
        clc
        adc #SPRPTR
        sta $43f8,x
        sta $c3f8,x
        dex
        bpl -
.if !TEST
        lda #<C_SPRITE_X
        sta $d000
        sta $d004
        lda #<(C_SPRITE_X + 24)
        sta $d002
        sta $d006
        lda #C_SPRITE_Y
        sta $d001
        sta $d003
        lda #C_SPRITE_Y + 21
        sta $d005
        sta $d007
        lda #0
        sta $d010
        sta $d017               ; no expansion
        sta $d01d
        sta $d01b               ; in front of the bitmap
        lda #$0f
        sta $d015
        sta $d01c               ; multicolor
        lda #C_WHITE
        sta $d025
        lda #C_DGREY
        sta $d026
        lda #C_LGREY
        ldx #3
-       sta $d027,x
        dex
        bpl -
.fi
        rts
        .cerror C_SPRITE_X + 24 > 255, "sprite x needs the ninth bit"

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

; write the element \2 (signed byte) into the four table reads of term \1
cpatch  .macro
        lda \2
        eor #$80                ; m + 128, at least 1 (no element is -128)
        sec
        sbc #1
        sta \1.sl+1
        sta \1.sh+1
        lda \2
        eor #$7f                ; 127 - m = 255 - (m + 128)
        sta \1.dl+1
        sta \1.dh+1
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

; all vertices (model and shadow outline) rotated into c_rx, c_ry, c_rz
craft_rotate
        #cpatch cx0, m_x0
        #cpatch cx1, m_x1
        #cpatch cx2, m_x2
        #cpatch cy1, m_y1
        #cpatch cy2, m_y2
        #cpatch cz0, m_z0
        #cpatch cz1, m_z1
        #cpatch cz2, m_z2
        ldx #C_NALL - 1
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
        bmi +
        jmp crot
+       rts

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

; ------------------------------------------------------------ setup of a frame
craft_setup
        jsr craft_matrix
        jsr craft_rotate
        jsr craft_light
.if FLY
        lda nsteps              ; no tick since the last picture: the floor stays, only the view is redone
        beq +
        jsr fly_contact         ; ground, camera height (c_camh), view of the craft
        jmp ++
+       jsr fview
+
.else
        lda fz                  ; camera height: the user's, raised over high ground
        clc
        adc #C_SHIPREL
        tay
        lda fx
        clc
        adc #64
        jsr ground
        clc
        adc #C_CLEARANCE
        cmp camhv
        bcs +
        lda camhv
+       sta c_camh
.fi
.if OCCLUDE
        jsr mk_init             ; the sprite height is known now: the window of the cover
.fi
        ; shadow: project the outline onto the ground
        lda #255
        sta c_zmin
        ldx #0
        stx c_i
cshad   ldx c_i
        lda c_rz+C_NVERT,x      ; z8 = z >> 1, and 1/z there
        cmp #$80
        ror a
        sta c_z8
        clc
        adc #64
        cmp c_zmin
        bcs +
        sta c_zmin
+       tay
        lda c_recip,y
        sta c_rc
        lda c_rx+C_NVERT,x
        cmp #$80
        ror a
        sta c_cx
        lda fz
        clc
        adc #C_SHIPREL
        clc
        adc c_z8
        tay
        lda fx
        clc
        adc #64
        clc
        adc c_cx
        jsr ground
        sta c_tmp
        lda c_camh              ; y = CY + (camh - g) / z
        sec
        sbc c_tmp
        ldy c_rc
        jsr umul
        lda c_i
        clc
        adc #NCORN
        tax
        lda prod+1
        clc
        adc #SCR_CY
        sta scrylo,x
        lda #0
        sta scryhi,x
        sta scrxhi,x
        lda c_cx                ; x = CX + x / z, towards the centre
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda c_cx
        bmi csneg
        lda prod+1
        clc
        adc #SCR_CX
        jmp csx
csneg   lda #SCR_CX
        sec
        sbc prod+1
csx     sta scrxlo,x
        inc c_i
        lda c_i
        cmp #4
        beq +
        jmp cshad
+
        lda c_zmin              ; row of the nearest point
        clc
        adc #C_SHIPREL - 64
        clc
        adc fz
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        sta c_srow
        rts

; the shadow quad as two triangles, level 0 = black
draw_shadow
        lda #0
        sta level
        lda #NCORN
        sta face_index
        lda #NCORN + 1
        sta face_index+1
        lda #NCORN + 2
        sta face_index+2
        lda #3
        sta plimit
        jsr draw_polyn
        lda #NCORN + 2
        sta face_index+1
        lda #NCORN + 3
        sta face_index+2
        jmp draw_polyn

; ------------------------------------------------------------ sprites
craft_draw
        lda #<SPRDATA
        sta c_ptr
        lda backhi
        and #$80
        ora #$40 + >SPRDATA
        sta c_ptr+1
        ldy #0
        tya
-       sta (c_ptr),y
        iny
        bne -

        ; vertices in canvas pixels
        ldx #C_NVERT - 1
cproj   lda c_rz,x
        cmp #$80
        ror a
        clc
        adc #64
        tay
        lda c_recip,y
        sta c_rc
        lda c_rx,x
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda prod+1
        lsr a
        ldy c_rx,x
        bmi cpneg
        clc
        adc #C_HALFW
        jmp cpx1
cpneg   eor #$ff
        sec
        adc #C_HALFW
cpx1    sta c_vx,x
        lda c_ry,x              ; line = (2 * below + y) / z - offset
        clc
        adc c_rb2
        ldy c_rc
        jsr umul
        lda prod+1
        sec
        sbc c_voff
        sta c_vy,x
        dex
        bpl cproj

        lda #0
        sta c_i
cface   ldx c_i
        ldy c_fa,x
        lda c_vx,y
        sta c_tri
        sta c_tri+6
        lda c_vy,y
        sta c_tri+1
        sta c_tri+7
        ldy c_fb,x
        lda c_vx,y
        sta c_tri+2
        lda c_vy,y
        sta c_tri+3
        ldy c_fc,x
        lda c_vx,y
        sta c_tri+4
        lda c_vy,y
        sta c_tri+5
        ; visible: (p1 - p0) x (p2 - p0) > 0
        lda c_tri+5
        sec
        sbc c_tri+1
        tay
        lda c_tri+2
        sec
        sbc c_tri
        jsr smul
        lda prod
        sta c_tmp
        lda prod+1
        sta c_tmp+1
        lda c_tri+4
        sec
        sbc c_tri
        tay
        lda c_tri+3
        sec
        sbc c_tri+1
        jsr smul
        lda c_tmp
        sec
        sbc prod
        sta c_tmp
        lda c_tmp+1
        sbc prod+1
        bmi cfnext
        ora c_tmp
        beq cfnext
        ldx c_i
        lda c_ffix,x
        bne cfpat
        lda c_light             ; lit face: normal . light
        sta c_dot
        lda c_light+1
        sta c_dot+1
        lda c_light+2
        sta c_dot+2
        ldy c_fny,x
        lda c_fnz,x
        sta c_tmp
        lda c_fnx,x
        ldx c_tmp
        jsr cdot
        tay
        lda c_litpat,y
cfpat   sta c_pat
        jsr triangle
cfnext  inc c_i
        lda c_i
        cmp #C_NFACE
        beq +
        jmp cface
+
.if OCCLUDE
        jmp apply_cover
.else
        rts
.fi

; fill the triangle c_tri (clockwise on screen) with c_pat
triangle
        ldx #0                  ; edges 0-1, 1-2, 2-0: walk each from top to bottom
tedge   lda c_tri+3,x
        cmp c_tri+1,x
        bne +
        jmp tskip
+       bcc tleft
        lda #<c_right           ; downwards: right side
        sta tstore+1
        lda #>c_right
        sta tstore+2
        lda c_tri+1,x
        sta c_top
        lda c_tri+3,x
        sta c_boty
        lda c_tri+2,x
        sta c_botx
        lda c_tri,x
        jmp tslope
tleft   lda #<c_left            ; upwards: left side
        sta tstore+1
        lda #>c_left
        sta tstore+2
        lda c_tri+3,x
        sta c_top
        lda c_tri+1,x
        sta c_boty
        lda c_tri,x
        sta c_botx
        lda c_tri+2,x
tslope  sta c_acc+1             ; x of the upper end
        lda #$80
        sta c_acc
        stx c_tmp+1
        lda c_boty
        sec
        sbc c_top
        sta c_dy
        lda c_botx
        sec
        sbc c_acc+1
        php                     ; sign of dx
        bcs +
        eor #$ff
        adc #1
+       ldy #0                  ; slope = |dx| * 256 / dy: integer part ...
-       cmp c_dy
        bcc +
        sbc c_dy
        iny
        bne -
+       sty c_slo+1
        ldx #8                  ; ... and 8 fraction bits
-       asl a
        cmp c_dy
        bcc +
        sbc c_dy
+       rol c_slo
        dex
        bne -
        plp
        bcs +
        lda #0                  ; negative: -slope
        sec
        sbc c_slo
        sta c_slo
        lda #0
        sbc c_slo+1
        sta c_slo+1
+       ldy c_top
twalk   lda c_acc+1
tstore  sta c_left,y            ; patched: left or right side
        clc
        lda c_acc
        adc c_slo
        sta c_acc
        lda c_acc+1
        adc c_slo+1
        sta c_acc+1
        iny
        cpy c_boty
        bne twalk
        ldx c_tmp+1
tskip   inx
        inx
        cpx #6
        beq +
        jmp tedge
+
        lda c_tri+1             ; rows min(y) .. max(y) - 1
        cmp c_tri+3
        bcc +
        lda c_tri+3
+       cmp c_tri+5
        bcc +
        lda c_tri+5
+       tax
        lda c_tri+1
        cmp c_tri+3
        bcs +
        lda c_tri+3
+       cmp c_tri+5
        bcs +
        lda c_tri+5
+       sta c_ymax
        cpx c_ymax
        bcc tspan
        rts
tspan   lda c_left,x
        cmp c_right,x
        bcs tnrow
        pha
        and #3
        tay
        lda c_lmask,y
        sta c_mask
        lda c_right,x
        sec
        sbc #1
        pha
        and #3
        tay
        lda c_rmask,y
        sta c_rm
        pla
        lsr a
        lsr a
        sta c_cr                ; last column
        lda c_rowofs,x
        sta c_base
        stx c_tmp
        pla
        lsr a
        lsr a
        tax                     ; X = first column
        lda c_base
        clc
        adc c_colofs,x
        tay
        cpx c_cr
        bne tfirst
        lda c_mask               ; one byte
        and c_rm
        sta c_mask
        jmp tmasked
tfirst  lda (c_ptr),y           ; left edge byte
        eor c_pat
        and c_mask
        eor (c_ptr),y
        sta (c_ptr),y
        lda c_rm
        sta c_mask
-       inx
        lda c_base
        clc
        adc c_colofs,x
        tay
        cpx c_cr
        beq tmasked             ; right edge byte
        lda c_pat
        sta (c_ptr),y
        jmp -
tmasked lda (c_ptr),y
        eor c_pat
        and c_mask
        eor (c_ptr),y
        sta (c_ptr),y
        ldx c_tmp
tnrow   inx
        cpx c_ymax
        bne tspan
        rts

.if OCCLUDE
; ------------------------------------------------------------ the craft hides behind what is nearer
; Everything drawn after the tile row of the craft's shadow is nearer than the craft. The bitmap
; rows and columns under the craft's canvas (MK_ROWS rows from mk_r0 on, MK_COLS pixels from
; MK_C0) have a cover bit per pixel, 3 bytes a row: poly16.asm calls mark_cover after every
; polygon drawn while mk_on is set, and craft_draw cuts the sprite pixels away at the end
; (apply_cover). ref/lander_ship.py: render_world (cover) and sprite_canvas.

; per frame, after the sprite height is known: the first bitmap row under the canvas, empty cover
mk_init
        lda c_spry
        sec
        sbc #50
        cmp #$80
        ror a                   ; (c_spry - 50) >> 1, may be negative
        sta mk_r0
        lda #0
        sta mk_on
        lda mk_any
        beq +                   ; nothing was marked last frame: the plane is clear
        lda #0
        sta mk_any
        ldx #MK_ROWS * 3 - 1
-       sta cover,x
        dex
        bpl -
+       rts

; the polygon just filled covers rows ymin .. ymax - 1, pixels left .. right - 1 of each row
mk_out  rts
mark_cover
        lda ymax
        sec
        sbc mk_r0
        beq mk_out              ; no row in the window
        bmi mk_out
        cmp #MK_ROWS
        bcc +
        lda #MK_ROWS
+       sta mk_end              ; window row after the last
        lda ymin
        sec
        sbc mk_r0
        bpl +
        lda #0
+       cmp mk_end
        bcs mk_out
        sta mk_i
mk_row  lda mk_i
        clc
        adc mk_r0
        tax                     ; bitmap row
        lda left,x
        sec
        sbc #MK_C0
        bcs +
        lda #0                  ; starts left of the window
+       cmp #MK_COLS
        bcs mk_next             ; starts right of it
        sta mk_l
        lda right,x
        cmp #MK_C0 + 1
        bcc mk_next             ; ends left of it
        sbc #MK_C0 + 1          ; carry is set: the last pixel
        cmp #MK_COLS
        bcc +
        lda #MK_COLS - 1
+       cmp mk_l
        bcc mk_next             ; empty
        sta mk_e
        lsr a
        lsr a
        lsr a
        sta mk_lb
        lda mk_e
        and #7
        tay
        lda mk_last,y
        sta mk_lm
        lda mk_l
        lsr a
        lsr a
        lsr a
        sta mk_fb
        lda mk_l
        and #7
        tay
        lda mk_first,y
        sta mk_fm
        ldy mk_i
        lda mk_row3,y
        clc
        adc mk_fb
        tax                     ; the cover byte of the span's first pixel
        ldy mk_fb
        lda #1
        sta mk_any
mk_b    lda #$ff
        cpy mk_fb
        bne +
        and mk_fm
+       cpy mk_lb
        bne +
        and mk_lm
+       ora cover,x
        sta cover,x
        inx
        iny
        cpy mk_lb
        beq mk_b
        bcc mk_b
mk_next inc mk_i
        lda mk_i
        cmp mk_end
        bne +
        rts
+       jmp mk_row

; clear the sprite pixels that are covered (the 4 sprites of the back buffer, c_ptr)
; apply_cover: the craft; apply_plume: the exhaust (plume.asm), its canvas is MK_PDY rows lower
apply_plume
        lda #MK_PDY
        bne ac_go
apply_cover
        lda #0
ac_go   sta ac_o
        lda mk_any
        bne +
        rts                     ; nothing covered
+       lda c_spry
        and #1                  ; canvas row y is on cover row (y + parity) >> 1
        sta ac_p
        lda #0
        sta ac_y
ac_row  lda ac_y
        clc
        adc ac_p
        lsr a
        clc
        adc ac_o
        tax
        lda mk_row3,x
        tax
        lda cover,x
        sta ac_c0
        lda cover+1,x
        sta ac_c1
        lda cover+2,x
        sta ac_c2
        ora ac_c0
        ora ac_c1
        beq ac_next
        ldx ac_y
        ldy c_rowofs,x
        lda ac_c0
        jsr ac_hi               ; the left sprite: 4 pixels a byte, 3 bytes
        lda ac_c0
        jsr ac_lo
        lda ac_c1
        jsr ac_hi
        tya
        clc
        adc #61                 ; the right sprite, 64 bytes on
        tay
        lda ac_c1
        jsr ac_lo
        lda ac_c2
        jsr ac_hi
        lda ac_c2
        jsr ac_lo
ac_next inc ac_y
        lda ac_y
        cmp #MK_LINES
        bne ac_row
        rts

; the high or low nibble of A: 4 cover bits, first pixel in bit 3; clears those pixels of the
; sprite byte at (c_ptr),y, then y + 1
ac_hi   lsr a
        lsr a
        lsr a
        lsr a
ac_lo   and #15
        tax
        lda ckeep,x
        and (c_ptr),y
        sta (c_ptr),y
        iny
        rts

cover   .fill MK_ROWS * 3, 0
mk_any  .byte 0                 ; something is marked in the plane
mk_on   .byte 0                 ; set while the polygons are nearer than the craft
mk_r0   .byte 0
mk_end  .byte 0
mk_i    .byte 0
mk_l    .byte 0
mk_e    .byte 0
mk_fb   .byte 0
mk_lb   .byte 0
mk_fm   .byte 0
mk_lm   .byte 0
ac_p    .byte 0
ac_o    .byte 0
ac_y    .byte 0
ac_c0   .byte 0
ac_c1   .byte 0
ac_c2   .byte 0
.fi

        .include "craft.inc"

c_rb2   .byte 0                 ; 2 * how far below the camera the picture is seen
c_voff  .byte 0                 ; screen line of canvas row 0, from the horizon
c_spry  .byte 0                 ; sprite height of the frame being drawn
c_st    .byte 0
c_ct    .byte 0
c_sy    .byte 0
c_cy    .byte 0
c_z1    .byte 0
c_z2    .byte 0
m_x0    .byte 0                 ; rotation matrix, rows x, y, z (y has no x0)
m_x1    .byte 0
m_x2    .byte 0
m_y1    .byte 0
m_y2    .byte 0
m_z0    .byte 0
m_z1    .byte 0
m_z2    .byte 0
c_light .fill 3, 0              ; light in model space
c_dot   .fill 3, 0
c_va    .byte 0
c_vb    .byte 0
c_vc    .byte 0
c_rx    .fill C_NALL, 0
c_ry    .fill C_NALL, 0
c_rz    .fill C_NALL, 0
c_vx    .fill C_NVERT, 0
c_vy    .fill C_NVERT, 0
c_left  .fill 42, 0
c_right .fill 42, 0
