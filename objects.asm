; Boxes, pyramids, towers and trees on the ground (stage 5). ref/lander_objects.py is
; the spec.
;
; draw_object  from the tile loop right after the quad of a tile that has an object:
;              A = the kind (1 .. 4, the byte of the object map), fl = the tile's front
;              left corner, krow = its row. Needs the corner arrays and the row recips
;              rrow of draw_land and the fog table ob_fog patched per row.
;
; The footprint is the tile shrunk about the crossing of its diagonals, on the projected
; corners: b0 = fl + (br - fl) >> s, b2 = br - (br - fl) >> s and the same on the other
; diagonal for b1, b3 (s = 4 for boxes and pyramids, 2 for towers and trees). The tops are
; the footprint raised by height * r (r of the corner's row); a pyramid shape has one apex
; above the middle of the diagonal b0 - b2. The faces are table driven (fc_* and ok* in
; lander.inc, made from SPEC and FACES in the reference). No cell colours are touched: the
; faces use the two colour dither levels 16 + tone.

OB0     = NCORN + 4 * CRAFT     ; first point of the object in the corner arrays

; (a, b) -> slot: point[slot] = point[a] + (point[b] - point[a]) >> 2 or >> 4, x and y
inset   .macro
        ldx ob_a
        ldy ob_b
        sec
        lda \1,y
        sbc \1,x
        sta ob_t
        lda \2,y
        sbc \2,x
        cmp #$80                ; arithmetic shift right by 2
        ror a
        ror ob_t
        cmp #$80
        ror a
        ror ob_t
        bit ob_more             ; bit 7: and by 2 more
        bpl +
        cmp #$80
        ror a
        ror ob_t
        cmp #$80
        ror a
        ror ob_t
+       sta ob_t+1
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
raise   .macro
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

; footprint point \3 (slot) from the corners in the variables \1 and \2
corner  .macro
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
        tax
        lda okmore,x
        sta ob_more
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
        ldx ob_kind
        lda okshape,x
        beq +
        jmp ob_pyramid
+
        lda okh,x               ; box shape: tops of the front and back corners
        ldy ob_rf
        jsr umul
        lda prod+1
        sta ob_hf
        lda okh,x
        ldy ob_rb
        jsr umul
        lda prod+1
        sta ob_hb
        #raise 0, 4, ob_hf
        #raise 1, 5, ob_hb
        #raise 2, 6, ob_hb
        #raise 3, 7, ob_hf
        jmp ob_range
ob_pyramid
        lda ob_rf               ; pyramid shape: the apex, middle of b0 - b2, raised by
        clc                     ; height * mean r
        adc ob_rb
        ror a
        tay
        lda okh,x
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
ob_range
        ldx ob_kind             ; the faces of this kind: okfirst .. okend-1
        lda okend,x
        sta ob_end
        lda okfirst,x
        tax

; draw the faces X .. ob_end-1
ob_fnext
        stx ob_f
        lda fc_test,x
        beq ob_fdraw
        cmp #2
        beq ob_ftestr
        bcs ob_fcross
        sec                     ; 1: left face, b1.x < b0.x
        lda scrxlo+OB0+1
        sbc scrxlo+OB0
        lda scrxhi+OB0+1
        sbc scrxhi+OB0
        bpl ob_fskip
        bmi ob_fdraw
ob_ftestr
        sec                     ; 2: right face, b2.x > b3.x, that is b3.x < b2.x
        lda scrxlo+OB0+3
        sbc scrxlo+OB0+2
        lda scrxhi+OB0+3
        sbc scrxhi+OB0+2
        bpl ob_fskip
        bmi ob_fdraw
ob_fcross
        jsr ob_cross            ; 3: the first three points run clockwise
        bcc ob_fskip
ob_fdraw
        ldx ob_f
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
        lda fc_level,x          ; tone 0 .. 4, faded by the fog of the row
        tax
        jsr ob_fog
        clc
        adc #TWO_COLOUR         ; the two colour dither: pat_even / pat_odd 16 + tone
        sta level
        jsr draw_polyn
ob_fskip
        ldx ob_f
        inx
        cpx ob_end
        beq +
        jmp ob_fnext
+       rts

; carry set if the three points of face ob_f (slots fc_v0..2) run clockwise:
; dx1 * dy2 - dx2 * dy1 > 0, differences of the low bytes (each fits a signed byte)
ob_cross
        ldx ob_f
        lda fc_v0,x             ; dx1 * dy2 - dx2 * dy1 > 0 (differences of low bytes)
        sta ob_p0
        lda fc_v1,x
        sta ob_p1
        lda fc_v2,x
        sta ob_p2
        ldx ob_p0
        ldy ob_p1
        sec
        lda scrxlo+OB0,y
        sbc scrxlo+OB0,x
        sta ob_dx1
        sec
        lda scrylo+OB0,y
        sbc scrylo+OB0,x
        sta ob_dy1
        ldy ob_p2
        sec
        lda scrxlo+OB0,y
        sbc scrxlo+OB0,x
        sta ob_dx2
        sec
        lda scrylo+OB0,y
        sbc scrylo+OB0,x
        sta ob_dy2
        lda ob_dx1
        ldy ob_dy2
        jsr smul
        lda prod
        sta ob_c
        lda prod+1
        sta ob_c+1
        lda ob_dx2
        ldy ob_dy1
        jsr smul
        sec
        lda ob_c
        sbc prod
        sta ob_t
        lda ob_c+1
        sbc prod+1
        bmi ob_cno
        ora ob_t
        beq ob_cno
        sec
        rts
ob_cno  clc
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

; scr[ob_dst] = scr[ob_a] + (scr[ob_b] - scr[ob_a]) >> 2 or 4 (ob_more bit 7)
ob_inset
        #inset scrxlo, scrxhi
        #inset scrylo, scryhi
        rts

ob_fog  lda fogtab,x            ; patched per row, like flevel_get
        rts

ob_kind .byte 0
ob_more .byte 0
ob_fl   .byte 0
ob_fr   .byte 0
ob_bl   .byte 0
ob_br   .byte 0
ob_a    .byte 0
ob_b    .byte 0
ob_dst  .byte 0
ob_t    .word 0
ob_c    .word 0
ob_r    .byte 0
ob_rf   .byte 0
ob_rb   .byte 0
ob_hf   .byte 0
ob_hb   .byte 0
ob_f    .byte 0
ob_end  .byte 0
ob_p0   .byte 0
ob_p1   .byte 0
ob_p2   .byte 0
ob_dx1  .byte 0
ob_dy1  .byte 0
ob_dx2  .byte 0
ob_dy2  .byte 0
ocol    .byte 0
ocol0   .byte 0
ocnt    .byte 0
okind   .fill TILESX
rrow    .fill TILESZ + 1
