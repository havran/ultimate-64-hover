; Boxes and pyramids on the ground (stage 5). ref/lander_objects.py is the spec.
;
; draw_object  from the tile loop right after the quad of a tile that has an object:
;              A = OBJ_BOX or OBJ_PYR (the byte of the object map), fl = the tile's
;              front left corner, krow = its row. Needs the corner arrays and the row
;              recips rrow of draw_land and the fog table ob_fog patched per row.
;
; The footprint is the tile shrunk to 7/8 about the crossing of its diagonals, on the
; projected corners: b0 = fl + (br - fl) >> 4, b2 = br - (br - fl) >> 4 and the same on
; the other diagonal for b1, b3. The tops are the footprint raised by height * r (r of the
; corner's row); a pyramid has one apex above the middle of the diagonal b0 - b2.
; The faces are table driven (fc_* in lander.inc, made from FACES in the reference).

OB0     = NCORN + 4 * CRAFT     ; first point of the object in the corner arrays
OBJ_BOX = 1
OBJ_PYR = 2

; (a, b) -> slot: point[slot] = point[a] + (point[b] - point[a]) >> 4, x and y
inset       .macro
        ldx ob_a
        ldy ob_b
        sec
        lda \1,y
        sbc \1,x
        sta ob_t
        lda \2,y
        sbc \2,x
        cmp #$80                ; arithmetic shift right by 4
        ror a
        ror ob_t
        cmp #$80
        ror a
        ror ob_t
        cmp #$80
        ror a
        ror ob_t
        cmp #$80
        ror a
        ror ob_t
        sta ob_t+1
        clc
        lda \1,x
        adc ob_t
        sta ob_r
        lda \2,x
        adc ob_t+1
        ldx ob_dst
        sta \2,x
        lda ob_r
        sta \1,x
        .endm

; the top of footprint point \1 (slot) goes to slot \2, raised by \3 lines
raise       .macro
        lda scrxlo+OB0+\1
        sta scrxlo+OB0+\2
        lda scrxhi+OB0+\1
        sta scrxhi+OB0+\2
        sec
        lda scrylo+OB0+\1
        sbc \3
        sta scrylo+OB0+\2
        lda scryhi+OB0+\1
        sbc #0
        sta scryhi+OB0+\2
        .endm

; footprint point: A = slot, ob_a / ob_b = the two corners
corner       .macro
        lda \1
        sta ob_a
        lda \2
        sta ob_b
        lda #OB0 + \3
        sta ob_dst
        jsr ob_inset
        .endm

draw_object
        sta ob_kind
        lda fl                  ; the four corners of the tile
        sta ob_fl
        clc
        adc #TILESX + 1
        sta ob_bl
        adc #1
        sta ob_br
        ldx ob_fl
        inx
        stx ob_fr
        #corner ob_fl, ob_br, 0
        #corner ob_br, ob_fl, 2
        #corner ob_bl, ob_fr, 1
        #corner ob_fr, ob_bl, 3
        ldy krow
        lda rrow,y
        sta ob_rf
        lda rrow+1,y
        sta ob_rb
        lda ob_kind
        cmp #OBJ_PYR
        bne +
        jmp ob_pyramid
+
        lda #OB_BOXH            ; box: tops of the front and back corners
        ldy ob_rf
        jsr umul
        lda prod+1
        sta ob_hf
        lda #OB_BOXH
        ldy ob_rb
        jsr umul
        lda prod+1
        sta ob_hb
        #raise 0, 4, ob_hf
        #raise 1, 5, ob_hb
        #raise 2, 6, ob_hb
        #raise 3, 7, ob_hf
        ldx #OB_BOXFACE
        ldy #OB_PYRFACE
        jmp ob_faces
ob_pyramid lda ob_rf               ; apex: middle of b0 - b2, raised by height * mean r
        clc
        adc ob_rb
        ror a
        tay
        lda #OB_PYRH
        jsr umul
        lda prod+1
        sta ob_hf
        clc
        lda scrxlo+OB0
        adc scrxlo+OB0+2
        sta ob_t
        lda scrxhi+OB0
        adc scrxhi+OB0+2
        cmp #$80
        ror a
        ror ob_t
        sta scrxhi+OB0+4
        lda ob_t
        sta scrxlo+OB0+4
        clc
        lda scrylo+OB0
        adc scrylo+OB0+2
        sta ob_t
        lda scryhi+OB0
        adc scryhi+OB0+2
        cmp #$80
        ror a
        ror ob_t
        sta ob_t+1
        sec
        lda ob_t
        sbc ob_hf
        sta scrylo+OB0+4
        lda ob_t+1
        sbc #0
        sta scryhi+OB0+4
        ldx #OB_PYRFACE
        ldy #OB_NFACES

; draw the faces X .. Y-1
ob_faces   sty ob_end
ob_fnext   stx ob_f
        lda fc_test,x
        beq ob_fdraw
        cmp #1
        bne ob_ftestr
        sec                     ; left face: b1.x < b0.x
        lda scrxlo+OB0+1
        sbc scrxlo+OB0
        lda scrxhi+OB0+1
        sbc scrxhi+OB0
        bpl ob_fskip
        bmi ob_fdraw
ob_ftestr  sec                     ; right face: b2.x > b3.x, that is b3.x < b2.x
        lda scrxlo+OB0+3
        sbc scrxlo+OB0+2
        lda scrxhi+OB0+3
        sbc scrxhi+OB0+2
        bpl ob_fskip
ob_fdraw   ldx ob_f
        lda fc_n,x
        sta plimit
        lda fc_v0,x
        clc
        adc #OB0
        sta face_index
        lda fc_v1,x
        clc
        adc #OB0
        sta face_index+1
        lda fc_v2,x
        clc
        adc #OB0
        sta face_index+2
        lda fc_v3,x
        clc
        adc #OB0
        sta face_index+3
        lda fc_cls,x
        sta tilev               ; paint takes the class from here
        lda fc_level,x
        tax
        jsr ob_fog
        sta level
        jsr draw_polyn
        jsr paint
ob_fskip   ldx ob_f
        inx
        cpx ob_end
        bne ob_fnext
        rts

; scr[ob_dst] = scr[ob_a] + (scr[ob_b] - scr[ob_a]) >> 4
ob_inset
        #inset scrxlo, scrxhi
        #inset scrylo, scryhi
        rts

ob_fog  lda fogtab,x            ; patched per row, like flevel_get
        rts

; X = map row (camtz + krow) & MAPMASK: okind[c] = the object on the visible tile c, or 0
ob_scan_row
        lda #0
        ldy #TILESX - 1
-       sta okind,y
        dey
        bpl -
        lda ocount,x
        beq ob_scan_done
        sta ocnt
        lda ostart_lo,x
        clc
        adc #<olist
        sta orow
        lda ostart_hi,x
        adc #>olist
        sta orow+1
        ldy #0
ob_scan lda (orow),y            ; map column of the object
        iny
        sec
        sbc ocol0
        and #MAPMASK
        cmp #TILESX
        bcs +
        tax
        lda (orow),y
        sta okind,x
+       iny
        dec ocnt
        bne ob_scan
ob_scan_done
        rts

ob_kind .byte 0
ob_fl   .byte 0
ob_fr   .byte 0
ob_bl   .byte 0
ob_br   .byte 0
ob_a    .byte 0
ob_b    .byte 0
ob_dst  .byte 0
ob_t    .word 0
ob_r    .byte 0
ob_rf   .byte 0
ob_rb   .byte 0
ob_hf   .byte 0
ob_hb   .byte 0
ob_f    .byte 0
ob_end  .byte 0
ocol    .byte 0
ocol0   .byte 0
ocnt    .byte 0
okind   .fill TILESX
rrow    .fill TILESZ + 1
