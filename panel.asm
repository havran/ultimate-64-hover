; The instrument panel of the flying build (FLY=1). ref/lander_panel.py is the spec.
;
; It stands in the five character rows that the landscape does not draw, in the bitmap
; and screen RAM of the back buffer, so it is double buffered like everything else.
; Every glyph is one cell drawn with pixel value %10: its colour is the low nibble of
; the cell's screen RAM. The static text is written into both buffers once.
;
; panel_init   once
; panel_draw   every frame, after craft_draw: fuel bar, height, speeds, score

; zero page: free here, poly16.asm is not running
pcl     = $80           ; cell number (row * 40 + column), 16 bit
pch     = $81
pbm     = $82           ; high byte of the bitmap of the buffer: $60 or $e0
pscr    = $83           ; high byte of its screen RAM: $40 or $c0
pncol    = $84           ; screen RAM byte of the cell
psc     = $85           ; 2 bytes: screen RAM address of the cell
pdst    = $87           ; 2 bytes: bitmap address of the cell
pv      = $89           ; 2 bytes: value to show
pw      = $8b           ; 2 bytes
dg      = $8d           ; 5 digits, most significant first
pcnt    = $92           ; how many digits to put
pidx    = $93
pfont   = $94
pfill   = $95

setcell .macro
        lda #<\1
        sta pcl
        lda #>\1
        sta pch
        .endm

panel_init
        lda #$60
        sta pbm
        lda #$40
        sta pscr
        jsr plabels
        lda #$e0
        sta pbm
        lda #$c0
        sta pscr
plabels lda #0
        sta pidx
-       ldx pidx
        lda p_lcell,x
        sta pcl
        lda p_lcellhi,x
        sta pch
        lda #PB_LABEL
        sta pncol
        lda p_lglyph,x
        jsr glyph_put
        inc pidx
        lda pidx
        cmp #P_NLABELS
        bcc -
        rts

; glyph A into the cell pcl/pch of the buffer pbm/pscr, screen RAM byte pncol
glyph_put
        asl a
        asl a
        asl a                   ; glyph * 8 < 256
        sta pfont
        lda pcl
        sta psc
        sta pdst
        lda pch
        sta pdst+1
        clc
        adc pscr
        sta psc+1
        ldy #0
        lda pncol
        sta (psc),y
        asl pdst                ; the bitmap of a cell: cell * 8
        rol pdst+1
        asl pdst
        rol pdst+1
        asl pdst
        rol pdst+1
        lda pdst+1
        clc
        adc pbm
        sta pdst+1
        ldx pfont
-       lda p_font,x
        sta (pdst),y
        inx
        iny
        cpy #8
        bcc -
        rts

cell_next
        inc pcl
        bne +
        inc pch
+       rts

; pcnt digits dg[0..] into the cells from pcl/pch
put_digits
        lda #0
        sta pidx
-       ldx pidx
        lda dg,x
        jsr glyph_put
        jsr cell_next
        inc pidx
        lda pidx
        cmp pcnt
        bcc -
        rts

; pv (< 1000) -> dg[0..2]
to_dec3 ldx #0
-       lda pv
        sec
        sbc #100
        tay
        lda pv+1
        sbc #0
        bcc +
        sta pv+1
        sty pv
        inx
        bne -
+       stx dg
        lda pv
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bne -
+       stx dg+1
        sta dg+2
        rts

; |velocity at f_vel + X| -> pw
abs16   lda f_vel+1,x
        bpl +
        lda #0
        sec
        sbc f_vel,x
        sta pw
        lda #0
        sbc f_vel+1,x
        sta pw+1
        rts
+       lda f_vel,x
        sta pw
        lda f_vel+1,x
        sta pw+1
        rts

panel_draw
        lda backhi
        sta pbm
        sec
        sbc #$20
        sta pscr
        ; fuel bar: fuel >> 5 pixels
        lda f_fuel+1
        asl a
        asl a
        asl a
        sta pfill
        lda f_fuel
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        ora pfill
        sta pfill
        lda #PB_RED
        ldx pfill
        cpx #P_FILL2
        bcc +
        lda #PB_YELLOW
        cpx #P_FILL1
        bcc +
        lda #PB_GREEN
+       sta pncol
        #setcell P_BAR
        lda #0
        sta pidx
-       lda pfill
        cmp #4
        bcc pbpart
        sbc #4
        sta pfill
        lda #P_BAR0 + 4
        bne pbput
pbpart  clc
        adc #P_BAR0
        ldx #0
        stx pfill
pbput   jsr glyph_put
        jsr cell_next
        inc pidx
        lda pidx
        cmp #P_BARCELLS
        bcc -
        ; height above the ground
        lda f_alt+1
        sec
        sbc f_floor
        sta pv
        lda #0
        sta pv+1
        jsr to_dec3
        lda #PB_WHITE
        sta pncol
        #setcell P_ALT
        lda #3
        sta pcnt
        jsr put_digits
        ; horizontal speed: the faster of |vx|, |vz|, / 8
        ldx #f_vx - f_vel
        jsr abs16
        lda pw
        sta pv
        lda pw+1
        sta pv+1
        ldx #f_vz - f_vel
        jsr abs16
        lda pw
        cmp pv
        lda pw+1
        sbc pv+1
        bcc +
        lda pw
        sta pv
        lda pw+1
        sta pv+1
+       lda #PB_GREEN
        sta pncol
        lda #<F_LANDVH
        cmp pv
        lda #>F_LANDVH
        sbc pv+1
        bcs +
        lda #PB_RED             ; faster than the craft may land
        sta pncol
+       .for i in range(3)
        lsr pv+1
        ror pv
        .next
        jsr to_dec3
        #setcell P_HSP
        lda #3
        sta pcnt
        jsr put_digits
        ; vertical speed: arrow and |vy| / 4
        ldx #f_vy - f_vel
        jsr abs16
        lda pw
        sta pv
        lda pw+1
        sta pv+1
        lsr pv+1
        ror pv
        lsr pv+1
        ror pv
        jsr to_dec3
        lda #PB_GREEN
        sta pncol
        lda f_vy
        clc
        adc #<F_LANDVY
        lda f_vy+1
        adc #>F_LANDVY
        bpl +
        lda #PB_RED             ; sinking faster than the craft may land
        sta pncol
+       lda #P_UP
        ldx f_vy+1
        bpl +
        lda #P_DOWN
+       pha
        #setcell P_VSPA
        pla
        jsr glyph_put
        #setcell P_VSP
        lda #3
        sta pcnt
        jsr put_digits
        ; score
        ldx #4
-       lda f_score,x
        sta dg,x
        dex
        bpl -
        lda #PB_YELLOW
        sta pncol
        #setcell P_SCORE
        lda #5
        sta pcnt
        jmp put_digits
