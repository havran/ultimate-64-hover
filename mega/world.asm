; The world in the REU, the window of its heights in the C64's memory, the radar (spec:
; mega/world.py and radar() in mega/ref_land.py).
;
; REU bank 0: the corners' heights, bit 7 = the tile with this near left corner is a pad; twice, by
; rows (page = z, byte = x) and by columns (page = x | $80, byte = z), each line 128 bytes and its
; first 32 again, so a piece never has to wrap.
; REU bank 1: the radar's rows as the picture takes them, a pixel a tile, two a byte (left = low
; nibble), twice: at align * $4000 + z * 128, byte k = the tiles 2k + align and 2k + align + 1.
; 64 bytes a row and the first RADAR_W / 2 again.
;
; C64, under the I/O: HWIN 16 x 16 heights, PWIN the same tiles' pad flags, both indexed
; (z & 15) * 16 + (x & 15), so the renderer only masks with 15.
;
;   reu_init     once: the maps from world_data into the REU
;   world_sync   after the craft has moved (camtx, camtz, fz): bring the window along
;   radar_draw   the radar into the picture, its rows straight from the REU

HWIN    = $d000
PWIN    = $d100
STAGE   = $02a0                 ; 32 bytes: what a DMA brings
HW      = 16                    ; the heights' window

; A = byte, Y = page, X = length: from bank 0 of the REU to STAGE
dma     sta $df04
        sty $df05
        stx $df07
        lda #0
        sta $df06
        sta $df08
        sta $df0a
        lda #<STAGE
        sta $df02
        lda #>STAGE
        sta $df03
        lda #$91                ; REU -> C64, now
        sta $df01
        rts

world_sync
        lda camtx               ; the radar's left column ...
        sec
        sbc #RADAR_W / 2
        and #127
        sta radx
        lda fz                  ; ... and top row: RADAR_J rows beyond the tile under the craft
        clc
        adc #C_SHIPREL
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc camtz
        clc
        adc #RADAR_J
        and #127
        sta radtop

        lda camtx
        sec
        sbc #7
        and #127
        sta nwx
        lda camtz
        sec
        sbc #1
        and #127
        sta nwz

        ; the heights: a row and a column for a step, all of it after a jump
        lda wvalid
        beq hall
        lda nwx
        sec
        sbc wx
        and #127
        sta wdx
        lda nwz
        sec
        sbc wz
        and #127
        sta wdz
        ora wdx
        beq hdone
        lda wdx
        jsr onestep
        bne hall
        lda wdz
        jsr onestep
        bne hall
        lda nwx
        sta wx
        lda nwz
        sta wz
        lda wdz
        beq hcol
        cmp #1
        bne +
        lda wz                  ; went on: the new row is the last one
        clc
        adc #HW - 1
        and #127
        jmp ++
+       lda wz
+       jsr hrowin
hcol    lda wdx
        beq hdone
        cmp #1
        bne +
        lda wx
        clc
        adc #HW - 1
        and #127
        jmp ++
+       lda wx
+       jsr hcolin
        jmp hdone
hall    lda nwx
        sta wx
        lda nwz
        sta wz
        lda #HW - 1
        sta wn
-       lda wz
        clc
        adc wn
        and #127
        jsr hrowin
        dec wn
        bpl -
hdone   lda #1
        sta wvalid
        rts

; Z set if the difference A (mod 128) is at most one tile
onestep cmp #0
        beq +
        cmp #1
        beq +
        cmp #127
+       rts

; row z = A of the height window, from column wx
hrowin  sta wline
        tay
        lda wx
        ldx #HW
        jsr dma
        lda #$34
        sta $01
        lda wline
        and #15
        tax
        lda maprowlo,x
        sta wbase
        ldy #0
-       tya
        clc
        adc wx
        and #15
        ora wbase
        tax
        lda STAGE,y
        and #$80
        sta PWIN,x
        lda STAGE,y
        and #$7f
        sta HWIN,x
        iny
        cpy #HW
        bne -
        lda #$35
        sta $01
        rts

; column x = A of the height window, from row wz
hcolin  sta wline
        ora #$80
        tay
        lda wz
        ldx #HW
        jsr dma
        lda #$34
        sta $01
        lda wline
        and #15
        sta wbase
        ldy #0
-       tya
        clc
        adc wz
        and #15
        tax
        lda maprowlo,x
        ora wbase
        tax
        lda STAGE,y
        and #$80
        sta PWIN,x
        lda STAGE,y
        and #$7f
        sta HWIN,x
        iny
        cpy #HW
        bne -
        lda #$35
        sta $01
        rts

; RADAR_D rows of RADAR_W / 2 bytes into the picture's top left, the far row on top; then the craft
radar_draw
        lda #1
        sta $df06               ; bank
        lda #0
        sta $df08               ; the length's high byte stays 0
        sta $df0a               ; both addresses count up
        lda radx
        lsr a
        sta radcol              ; the byte in the row, 0 .. 63
        lda #0
        bcc +
        lda #$40                ; the other alignment
+       sta radodd
        lda radtop
        sta radz
        ldx #0                  ; the picture's row
radrow  lda radz
        lsr a
        ora radodd
        sta $df05
        lda #0
        ror a                   ; (z & 1) * 128
        ora radcol
        sta $df04
        lda #0                  ; a transfer leaves the registers behind its end
        sta $df02
        txa
        clc
        adc #BUF
        sta $df03
        lda #RADAR_W / 2
        sta $df07
        lda #$91
        sta $df01
        lda radz
        sec
        sbc #1
        and #127
        sta radz
        inx
        cpx #RADAR_D
        bne radrow
        lda #RADAR_MARK * $11   ; the craft
        .for mrow = RADAR_J - 1, mrow < RADAR_J + 2, mrow += 1
        sta (BUF + mrow) * 256 + RADAR_W / 4 - 1
        sta (BUF + mrow) * 256 + RADAR_W / 4
        .next
        rts

wvalid  .byte 0                 ; 0: nothing in the window yet
wx      .byte 0                 ; the height window's first column and row
wz      .byte 0
nwx     .byte 0
nwz     .byte 0
wdx     .byte 0
wdz     .byte 0
wn      .byte 0
wline   .byte 0
wbase   .byte 0
radx    .byte 0                 ; the radar's left column and top row
radtop  .byte 0
radz    .byte 0
radcol  .byte 0
radodd  .byte 0

; ------------------------------------------------------------ start-up: the maps into the REU
LINEB   = $0300                 ; a page (scrylo's: not used yet)
PACKED  = LINEB + 128
RADLINE = 64 + RADAR_W / 2      ; bytes of a radar row in the REU
        .cerror PACKED + RADLINE > $0400, "the radar's row does not fit the page"

reuinit .macro
        lda #0
        sta iz                  ; the heights by rows
-       lda iz
        jsr rowptr
        ldy #127
-       lda (wptr),y
        sta LINEB,y
        dey
        bpl -
        ldy iz
        jsr stash
        inc iz
        bpl --

        lda #0
        sta ix                  ; by columns
outer0  lda #0
        sta iz
-       lda iz
        jsr rowptr
        ldy ix
        lda (wptr),y
        ldx iz
        sta LINEB,x
        inc iz
        bpl -
        lda ix
        ora #$80
        tay
        jsr stash
        inc ix
        bpl outer0

        lda #0
        sta iz                  ; the radar: a row of colours ...
outer1  lda #0
        sta ix
-       jsr rcolour
        ldx ix
        sta LINEB,x
        inc ix
        bpl -
        lda #0
        sta ialign              ; ... packed two tiles a byte, at both alignments
pack    lda ialign
        sta ix
        ldx #0
-       lda ix
        and #127
        tay
        lda LINEB,y
        and #$0f
        sta itile
        iny
        tya
        and #127
        tay
        lda LINEB,y
        and #$f0
        ora itile
        sta PACKED,x
        inc ix
        inc ix
        inx
        cpx #RADLINE
        bne -
        lda iz
        lsr a
        ldy ialign
        beq +
        ora #$40
+       sta $df05
        lda #0
        ror a
        sta $df04
        lda #1
        sta $df06
        lda #<PACKED
        sta $df02
        lda #>PACKED
        sta $df03
        lda #RADLINE
        sta $df07
        lda #0
        sta $df08
        sta $df0a
        lda #$90                ; C64 -> REU, now
        sta $df01
        inc ialign
        lda ialign
        cmp #2
        bne pack
        inc iz
        bmi +
        jmp outer1
+       rts

; wptr = world_data's row z = A (wptr2: the next one)
rowptr  pha
        jsr rowaddr
        sta wptr
        sty wptr + 1
        pla
        clc
        adc #1
        and #127
        jsr rowaddr
        sta wptr2
        sty wptr2 + 1
        rts
rowaddr lsr a                   ; A, Y = world_data + A * 128
        tay
        lda #0
        ror a
        clc
        adc #<world_data
        pha
        tya
        adc #>world_data
        tay
        pla
        rts

; LINEB (128 bytes and the first 32 again) to page Y of bank 0
stash   sty $df05
        ldx #31
-       lda LINEB,x
        sta LINEB + 128,x
        dex
        bpl -
        lda #0
        sta $df04
        sta $df06
        sta $df08
        sta $df0a
        lda #<LINEB
        sta $df02
        lda #>LINEB
        sta $df03
        lda #160
        sta $df07
        lda #$90                ; C64 -> REU, now
        sta $df01
        rts

; A = the radar's colour of tile (ix, iz), in both nibbles
rcolour lda iz
        jsr rowptr
        ldy ix
        lda (wptr),y
        bmi cpad
        sta itile
        tya
        clc
        adc #1
        and #127
        tay
        lda (wptr),y
        ora (wptr2),y
        ldy ix
        ora (wptr2),y
        ora itile
        and #$7f
        beq csea
        lda itile
        cmp #RADAR_HIGH_FROM
        bcs chigh
        cmp #RADAR_MID_FROM
        bcs cmid
        lda #RADAR_LOW * $11
        rts
cmid    lda #RADAR_MID * $11
        rts
chigh   lda #RADAR_HIGH * $11
        rts
csea    lda #RADAR_SEA * $11
        rts
cpad    lda #RADAR_PAD * $11
        rts

ix      .byte 0
iz      .byte 0
itile   .byte 0
ialign  .byte 0
        .endm
