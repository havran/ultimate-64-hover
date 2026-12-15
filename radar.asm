; The radar of the flying build (FLY=1): a window of the packed map around the craft
; in the right eight cells of the panel. ref/lander_radar.py is the spec.
;
; radar_init   once: screen RAM and colour RAM of the radar cells
; radar_draw   every frame, after the panel: the back buffer's bitmap
; The packed map (rmap, 4 tiles a byte, 16 bytes a row) is at $b000, see lander.asm.

; zero page: the panel's temporaries, the panel is not running
rd_src  = $80           ; 2 bytes: row of the packed map
rd_dst  = $82           ; 2 bytes: first line of the window row in the bitmap
rd_j    = $84           ; window row 0 (far) .. 19
rd_tz   = $85           ; map row of it
rd_bx   = $86           ; first byte (4 tiles) of the window in a map row
rd_buf  = $87           ; 8 bytes
rd_ctx  = $8f           ; tile under the craft
rd_ctz  = $90
rd_mi   = $91           ; mark: tile column in the window, row, value
rd_mj   = $92
rd_mv   = $93
rd_x0   = $94           ; window's first tile column
rd_mk   = $95

radar_init
        ldy #39
-       ldx rd_cells,y
        lda #R_SCREEN
        sta $4000 + RD_FIRST,x
        sta $c000 + RD_FIRST,x
        lda #R_COLOUR
        sta $d800 + RD_FIRST,x
        dey
        bpl -
        rts

radar_draw
        lda f_ctx               ; the tile under the craft, from fly_contact
        sta rd_ctx
        lda f_ctz
        sta rd_ctz
        lda rd_ctx
        lsr a
        lsr a
        sec
        sbc #4
        and #15
        sta rd_bx
        asl a
        asl a
        sta rd_x0
        lda rd_ctz              ; row 0 is ten tiles beyond the craft
        clc
        adc #10
        and #63
        sta rd_tz
        lda #0
        sta rd_j
rd_row  lda rd_tz               ; the map row's 16 bytes
        asl a
        asl a
        asl a
        asl a
        sta rd_src
        lda rd_tz
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc #>rmap
        sta rd_src+1
        ldx #0
-       txa
        clc
        adc rd_bx
        and #15                 ; the map wraps round
        tay
        lda (rd_src),y
        sta rd_buf,x
        inx
        cpx #8
        bcc -
        ldx rd_j
        lda rd_dstlo,x
        sta rd_dst
        lda rd_dsthi,x
        clc
        adc backhi
        sta rd_dst+1
        ldx #0
        ldy #0
-       lda rd_buf,x            ; a tile row is two lines of the bitmap
        sta (rd_dst),y
        iny
        sta (rd_dst),y
        tya
        clc
        adc #7
        tay
        inx
        cpx #8
        bcc -
        lda rd_tz
        sec
        sbc #1
        and #63
        sta rd_tz
        inc rd_j
        lda rd_j
        cmp #20
        bcc rd_row
        ; the pad, if it is outside the window: a dot on the edge towards it
        lda #R_PADCX
        sec
        sbc rd_x0
        and #63
        sta rd_mi
        lda rd_ctz
        clc
        adc #R_PADK
        and #63
        sta rd_mj
        lda rd_mi
        cmp #32
        bcs rd_pad
        lda rd_mj
        cmp #20
        bcc rd_craft
rd_pad  lda rd_mi
        cmp #32
        bcc rd_xok
        cmp #48
        bcc rd_xr
        lda #0
        beq rd_xset
rd_xr   lda #31
rd_xset sta rd_mi
rd_xok  lda rd_mj
        cmp #20
        bcc rd_yok
        cmp #42
        bcc rd_yb
        lda #0
        beq rd_yset
rd_yb   lda #19
rd_yset sta rd_mj
rd_yok  lda #3
        sta rd_mv
        jsr rd_mark
rd_craft
        lda rd_ctx              ; the craft: blinking black / white
        sec
        sbc rd_x0
        and #63
        sta rd_mi
        lda #10
        sta rd_mj
        lda f_blink
        lsr a
        lsr a
        lsr a
        and #1
        beq +
        lda #3
+       sta rd_mv
        ; falls into rd_mark

; value rd_mv on the tile (rd_mi, rd_mj) of the window
rd_mark ldx rd_mj
        lda rd_dstlo,x
        sta rd_dst
        lda rd_dsthi,x
        clc
        adc backhi
        sta rd_dst+1
        lda rd_mi
        lsr a
        lsr a
        asl a
        asl a
        asl a
        tay                     ; byte of the row: (column / 4) * 8
        lda rd_mi
        and #3
        sta rd_mk               ; pixel in the byte
        lda rd_mv
        asl a
        asl a
        clc
        adc rd_mk
        tax
        lda p_pix,x
        sta rd_mv               ; the pixel's bits
        ldx rd_mk
        lda p_msk,x
        sta rd_mk               ; the other pixels' bits
        lda (rd_dst),y
        and rd_mk
        ora rd_mv
        sta (rd_dst),y
        iny
        lda (rd_dst),y
        and rd_mk
        ora rd_mv
        sta (rd_dst),y
        rts
