; The terrain and the craft's preparation, part of land.asm: from the corners to the picture's span
; lists. Runs in the RAM under the I/O ($01 = $34), after tri.asm.

draw_land
        jsr cam_cells
        jsr craft_setup
        jsr shots_project

        ; corner (TILESX + 1) * row + column (row 0 nearest), in hires pixels:
        ; x = (CX << 7 - (HALFW + fx) * r + column * TILE * r) >> 7, y = CY + ((camh - h) * r >> 7)
        sec
        lda #<ZNEAR
        sbc fz
        sta zk
        lda #>ZNEAR
        sbc #0
        sta zk + 1
        lda #0
        sta krow
        sta vi
prow    ldx zk                  ; r = 1/z of this row
        lda zk + 1
        clc
        adc #>recipz
        sta rz + 2
rz      lda recipz,x            ; (page patched)
        sta recip
        ldx krow
        sta rowr,x
        sta cm1 + 1             ; patch the row's multiply
        sta cm3 + 1
        eor #$ff
        sta cm2 + 1
        sta cm4 + 1
        lda #TILE
        ldy recip
        jsr umul
        lda prod
        sta xstep
        lda prod + 1
        sta xstep + 1
        lda fx
        clc
        adc #HALFW
        ldy recip
        jsr umul
        sec                     ; sxacc = CX << 7 - (HALFW + fx) * r
        lda #<(SCR_CX * 128)
        sbc prod
        sta sxacc
        lda #>(SCR_CX * 128)
        sbc prod + 1
        sta sxacc + 1
        lda #0
        sbc #0
        sta sxacc + 2
        lda camtz
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow + 1
        lda camtx
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta mx
        lda #TILESX + 1
        sta ccount
pcol    ldy mx
        sec
        lda c_camh
        sbc (hrow),y
        tay
        sec
cm1     lda sqlo,y              ; patched: (camh - h) * r
cm2     sbc negsqlo,y
        sta ptmp
cm3     lda sqhi,y
cm4     sbc negsqhi,y
        asl ptmp                ; >> 7: the high byte and the low byte's top bit
        rol a
        tay
        lda #0
        rol a
        tax
        tya
        clc
        adc #SCR_CY
        ldy vi
        sta scrylo,y
        txa
        adc #0
        sta scryhi,y
        lda sxacc               ; x = sxacc >> 7
        asl a
        lda sxacc + 1
        rol a
        sta scrxlo,y
        lda sxacc + 2
        rol a
        sta scrxhi,y
        clc
        lda sxacc
        adc xstep
        sta sxacc
        lda sxacc + 1
        adc xstep + 1
        sta sxacc + 1
        bcc +
        inc sxacc + 2
+       inc vi
        lda mx
        clc
        adc #1
        and #MAPMASK
        sta mx
        dec ccount
        bne pcol
        clc
        lda zk
        adc #TILE
        sta zk
        bcc +
        inc zk + 1
+       inc krow
        lda krow
        cmp #TILESZ + 1
        beq +
        jmp prow
+       jsr inner_rows

; rows from the back to the front; in a row the outer tiles first (colorder)
tiles   lda #TILESZ - 1
        sta krow
trowl   lda camtz
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow + 1
        adc #>(PWIN - HWIN)
        sta padrow + 1
        lda hrow
        sta padrow
        inx
        txa
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow2
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow2 + 1
        ; fog step of this row: 8 * (TILESZ - 1 - krow) + fz >> 2 in the last FOGROWS rows, else 16
        lda #TILESZ - 1
        sec
        sbc krow
        ldx #16
        cmp #FOGROWS
        bcs +
        asl a
        asl a
        asl a
        sta ptmp
        lda fz
        lsr a
        lsr a
        clc
        adc ptmp
        tax
+       lda fogrowlo,x
        sta fogget + 1
        lda fogrowhi,x
        sta fogget + 2
        lda #0
        sta tcol
tcoll   ldx tcol
        lda colorder,x
        tax                     ; X = column
        ldy krow
        clc
        adc rowbase,y
        sta fl
        txa
        clc
        adc camtx
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta mx
        clc
        adc #1
        and #MAPMASK
        sta mx1
        ; the tile's class and level
        ldy mx
        lda (padrow),y
        bpl notpad
        lda #32                 ; pad
        sta tramp
        lda #8
        bne shade
notpad  ldy mx
        lda (hrow),y
        sta hfl
        ora (hrow2),y
        ldy mx1
        ora (hrow),y
        ora (hrow2),y
        bne land
        lda #16                 ; sea, every other tile darker: it is seen to move
        sta tramp
        lda camtz
        clc
        adc krow
        eor mx
        lsr a
        lda #2 + SEA_UP
        bcc shade
        lda #2 + SEA_UP - SEA_WAVE
        bne shade
land    lda #0
        sta tramp
        lda (hrow),y            ; front right - front left: rising to the right faces the light
        sec
        sbc hfl
        clc
        adc #32
        tay
        lda hfl
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc slopetab,y
        clc
        adc #5
        bmi dark
        cmp #3
        bcs +
dark    lda #3
+       cmp #13
        bcc shade
        lda #12
shade   tax
fogget  lda fogtab,x            ; (patched per row) fogged level
        ora tramp
        tax
        lda pidtab,x
        sta tpat
        ; one quad: front left, back left, back right, front right
        ldy fl
        .for k = 0, k < 4, k += 1
        corner := (k == 1 || k == 2 ? TILESX + 1 : 0) + (k >= 2 ? 1 : 0)
        lda scrxlo + corner,y
        sta vxl + k
        lda scrxhi + corner,y
        sta vxh + k
        lda scrylo + corner,y
        sta vyl + k
        lda scryhi + corner,y
        sta vyh + k
        .next
        ; monotone in y? If back left and front right are both above, or both below, front left and
        ; back right, two triangles instead (ref/lander.py split)
        #below 0, 1             ; y0 < y1 ?
        bpl mlow
        #below 2, 1
        bpl mquad
        #below 0, 3
        bpl mquad
        #below 2, 3
        bpl mquad
        bmi tsplit
mlow    #below 1, 0
        bpl mquad
        #below 1, 2
        bpl mquad
        #below 3, 0
        bpl mquad
        #below 3, 2
        bmi tsplit
mquad   jsr tri_draw
        jmp tnext
tsplit  lda fl
        sta face_index
        clc
        adc #TILESX + 1
        sta face_index + 1
        adc #1
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
        lda face_index + 2
        sta face_index + 1
        lda fl
        clc
        adc #1
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
tnext   jsr obj_tile            ; what stands on it
        inc tcol
        lda tcol
        cmp #TILESX
        beq +
        jmp tcoll
+       jsr pad_row             ; the number painted on a pad
        jsr saucer_row
        jsr shots_row
        lda krow
        cmp c_srow
        bne dcrow
        jsr draw_shadow
        jsr plume_draw          ; behind the craft
        lda f_mode              ; (a crashed one implodes, then sparks: craft_boom in saucers.asm)
        cmp #CRASHED
        bne +
        lda f_timer
        jmp craft_boom          ; (back to dcrow)
+       jsr draw_craft
dcrow   dec krow
        bmi +
        jmp trowl
+       rts

; ------------------------------------------------------------ the craft
; rotation, camera height (c_camh), shadow points and the tile row to draw them after
craft_setup
        jsr craft_matrix
        jsr craft_rotate
        jsr craft_light
        lda #255
        sta c_zmin
        lda #0
        sta c_i
cshad   ldx c_i
        lda c_rz + C_NVERT,x    ; z8 = z >> 1, and 1/z there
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
        lda c_rx + C_NVERT,x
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
        lda c_camh              ; y = CY + ((camh - g) * r >> 7)
        sec
        sbc c_tmp
        ldy c_rc
        jsr umul
        lda c_i
        clc
        adc #NCORN
        tax
        lda prod
        asl a
        lda prod + 1
        rol a
        tay
        lda #0
        rol a
        sta scryhi,x
        tya
        clc
        adc #SCR_CY
        sta scrylo,x
        bcc +
        inc scryhi,x
+       lda c_cx                ; x = CX +- (|x| * r >> 7)
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda prod
        asl a
        lda prod + 1
        rol a                   ; below 128: the shadow is narrow
        jsr put_x
        inc c_i
        lda c_i
        cmp #4
        beq +
        jmp cshad
+       lda c_zmin              ; row of the nearest point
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
        jmp pad_find

; screen x of point X: CX + A or CX - A by the sign of c_cx
put_x   bit c_cx
        bpl +
        eor #$ff
        sec
        adc #SCR_CX             ; CX - A
        sta scrxlo,x
        lda #0
        sta scrxhi,x
        rts
+       clc
        adc #SCR_CX
        sta scrxlo,x
        lda #0
        rol a
        sta scrxhi,x
        rts
