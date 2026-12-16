; The world (spec: mega/world.py, and radar() in mega/ref_land.py): 512 x 512 tiles made from a
; coarse map of 128 x 128 points, one every 4 tiles, that lies in the REU.
;
; REU bank 0: the coarse heights, bit 7 = a pad is shown in the cell of this point; twice, by rows
; (page = row, byte = column) and by columns (page = column | $80, byte = row), each line 128 bytes
; and its first 32 again, so a piece never has to wrap.
; REU bank 1: the radar's rows as the picture takes them, a pixel a cell, two a byte (left = low
; nibble), twice: at align * $4000 + row * 128, byte k = the cells 2k + align and 2k + align + 1.
; 64 bytes a row and the first RADAR_W / 2 again.
;
; C64, under the I/O: HWIN 16 x 16 heights, PWIN the same tiles' pad flags, both indexed
; (z & 15) * 16 + (x & 15), so the renderer only masks with 15. A strip of 16 corners is made from
; two lines of the coarse map whenever the window moves: bilinear, noise on the land, the pads.
;
;   reu_init     once: the coarse map from world_data into the REU
;   world_sync   after the craft has moved (camtx, camtz, fz): bring the window along
;   radar_draw   the radar into the picture, its rows straight from the REU, and the dots
;   nearest      the pad nearest to the radar's cell ccx, ccz

HWIN    = $d000
PWIN    = $d100
STAGE   = $02a0                 ; 32 bytes: a strip's corners, then two pieces of coarse lines
CPTS    = 6                     ; coarse points a strip can reach
CL_A    = STAGE + 16
CL_B    = STAGE + 16 + CPTS
HW      = 16                    ; the heights' window

; A = the low byte of the destination (page $02), Y = page: CPTS bytes of bank 0 from byte sp0
dmac    sta $df02
        lda #>STAGE
        sta $df03
        lda sp0
        sta $df04
        sty $df05
        lda #0
        sta $df06
        sta $df08
        sta $df0a
        lda #CPTS
        sta $df07
        lda #$91                ; REU -> C64, now
        sta $df01
        rts

; ccx, ccz = the radar's cell (4 x 4 tiles) under the craft
craftcell
        lda f_xh
        asl a
        asl a
        asl a
        asl a
        asl a
        asl a
        sta ntmp
        lda camtx
        lsr a
        lsr a
        ora ntmp
        sta ccx
        lda fz                  ; the tile under the craft
        clc
        adc #C_SHIPREL
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc camtz
        sta ccz
        lda f_zh
        adc #0
        and #1
        asl a
        asl a
        asl a
        asl a
        asl a
        asl a
        sta ntmp
        lda ccz
        lsr a
        lsr a
        ora ntmp
        sta ccz
        rts

world_sync
        jsr craftcell           ; the radar's left column and top row
        lda ccx
        sec
        sbc #RADAR_W / 2
        and #127
        sta radx
        lda ccz
        clc
        adc #RADAR_J
        and #127
        sta radtop

        lda camtx               ; the window's first column and row (9 bits)
        sec
        sbc #7
        sta nwx
        lda f_xh
        sbc #0
        and #1
        sta nwx + 1
        lda camtz
        sec
        sbc #1
        sta nwz
        lda f_zh
        sbc #0
        and #1
        sta nwz + 1

        ; the heights: a row and a column for a step, all of it after a jump
        lda wvalid
        beq hall
        ldx #2
-       sec
        lda nwx,x
        sbc wx,x
        sta wdx,x
        lda nwx + 1,x
        sbc wx + 1,x
        and #1
        sta wdx + 1,x
        dex
        dex
        bpl -
        lda wdx
        ora wdx + 1
        ora wdz
        ora wdz + 1
        beq hdone
        ldx #0
        jsr onestep
        bne hall
        ldx #2
        jsr onestep
        bne hall
        jsr wnew
        lda wdz
        ora wdz + 1
        beq hcol
        ldx #2                  ; went on: the new row is the last one, back: the first
        lda wdz + 1
        jsr step_line
        jsr hrowin
hcol    lda wdx
        ora wdx + 1
        beq hdone
        ldx #0
        lda wdx + 1
        jsr step_line
        jsr hcolin
        jmp hdone
hall    jsr wnew
        lda #HW - 1
        sta wn
-       lda wn
        ldx #2
        jsr line_at
        jsr hrowin
        dec wn
        bpl -
hdone   lda #1
        sta wvalid
        rts

wnew    ldx #3
-       lda nwx,x
        sta wx,x
        dex
        bpl -
        rts

; Z set if the difference at wdx + X is -1, 0 or 1 (mod 512)
onestep lda wdx + 1,x
        bne +
        lda wdx,x
        cmp #2
        bcs ++
        lda #0
        rts
+       cmp #1
        bne +
        lda wdx,x
        cmp #255
        rts
+       lda #1
        rts

; A = the high byte of a step (0: it was +1, 1: -1), X = 0 for x, 2 for z: the new line into scross
step_line
        cmp #0
        bne +
        lda #HW - 1
        jmp line_at
+       lda #0
; scross = the window's first line (X = 0: column, 2: row) + A
line_at clc
        adc wx,x
        sta scross
        lda wx + 1,x
        adc #0
        and #1
        sta scross + 1
        rts

; the corners of row scross from column wx on into the height window
hrowin  lda wx
        sta salong
        lda wx + 1
        sta salong + 1
        lda #0
        sta sdir
        jsr strip
        lda scross
        sta wline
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

; the corners of column scross from row wz on into the height window
hcolin  lda wz
        sta salong
        lda wz + 1
        sta salong + 1
        lda #$80
        sta sdir
        jsr strip
        lda scross
        sta wline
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

; STAGE[i] = height | pad flag of the corner i along the line scross from salong on (16 of them);
; sdir 0: a row (along = x), $80: a column (along = z). Spec: height() in mega/world.py.
strip   lda scross              ; the line lies sg of 4 from the coarse line sline
        and #3
        sta sg
        lda scross + 1
        asl a
        asl a
        asl a
        asl a
        asl a
        asl a
        sta stmp
        lda scross
        lsr a
        lsr a
        ora stmp
        sta sline
        lda salong + 1          ; the first coarse point along it
        asl a
        asl a
        asl a
        asl a
        asl a
        asl a
        sta stmp
        lda salong
        lsr a
        lsr a
        ora stmp
        sta sp0
        lda sline
        ora sdir
        tay
        lda #<CL_A
        jsr dmac
        lda sline
        clc
        adc #1
        and #127
        ora sdir
        tay
        lda #<CL_B
        jsr dmac

        lda #4                  ; the points across: v = a * (4 - sg) + b * sg
        sec
        sbc sg
        sta sgi
        ldx #CPTS - 1
vloop   lda CL_A,x
        and #$7f
        ldy sgi
        jsr umul                ; (keeps X)
        lda prod
        sta vlo,x
        lda prod + 1
        sta vhi,x
        lda CL_B,x
        and #$7f
        ldy sg
        jsr umul
        clc
        lda vlo,x
        adc prod
        sta vlo,x
        lda vhi,x
        adc prod + 1
        sta vhi,x
        dex
        bpl vloop

        lda salong
        and #3
        sta sf
        ldx #0                  ; X = the coarse step along
        jsr scell
        ldy #0                  ; Y = the corner
tloop   lda sacc                ; height = acc >> 4
        sta stmp
        lda sacc + 1
        asl stmp
        rol a
        asl stmp
        rol a
        asl stmp
        rol a
        asl stmp
        rol a
        cmp #0
        beq sput                ; the sea has no noise
        sta sh
        stx sk
        tya                     ; key = noisetab[z & 255] + x
        clc
        adc salong
        bit sdir
        bmi ncol
        ldx scross
        clc
        adc noisetab,x
        jmp nget
ncol    tax
        lda noisetab,x
        clc
        adc scross
nget    tax
        lda noisetab,x
        and #3
        sec
        sbc #2
        clc
        adc sh
        bpl +
        lda #0
+       ldx sk
sput    sta STAGE,y
        clc
        lda sacc
        adc sdel
        sta sacc
        lda sacc + 1
        adc sdel + 1
        sta sacc + 1
        inc sf
        lda sf
        cmp #4
        bne +
        lda #0
        sta sf
        inx
        jsr scell
+       iny
        cpy #HW
        beq +
        jmp tloop
+

        ldx #NPADS - 1          ; the pads lie flat over all that: PADN + 1 corners a side
ploop   bit sdir
        bmi padcol
        lda pad_zl,x            ; across a row: z
        sta pcross
        lda pad_zh,x
        sta pcross + 1
        lda pad_xl,x
        sta palong
        lda pad_xh,x
        sta palong + 1
        jmp pgo
padcol    lda pad_xl,x
        sta pcross
        lda pad_xh,x
        sta pcross + 1
        lda pad_zl,x
        sta palong
        lda pad_zh,x
        sta palong + 1
pgo     sec
        lda scross
        sbc pcross
        sta sd
        lda scross + 1
        sbc pcross + 1
        and #1
        bne pnext
        lda sd
        cmp #4
        bcs pnext
        sec
        lda palong
        sbc salong
        sta se
        lda palong + 1
        sbc salong + 1
        sta se + 1
        ldy #0                  ; Y = the pad's corner along
pk      tya
        clc
        adc se
        sta si
        lda se + 1
        adc #0
        and #1
        bne pskip
        lda si
        cmp #HW
        bcs pskip
        stx sk
        lda pad_h,x
        cpy #3                  ; the flag: PADN tiles a side
        beq +
        ldx sd
        cpx #3
        beq +
        ora #$80
+       ldx si
        sta STAGE,x
        ldx sk
pskip   iny
        cpy #4
        bne pk
pnext   dex
        bmi +
        jmp ploop
+       rts

; the coarse step X along: sdel = v[X + 1] - v[X], sacc = 4 v[X] + sf * sdel
scell   sec
        lda vlo + 1,x
        sbc vlo,x
        sta sdel
        lda vhi + 1,x
        sbc vhi,x
        sta sdel + 1
        lda vlo,x
        sta sacc
        lda vhi,x
        asl sacc
        rol a
        asl sacc
        rol a
        sta sacc + 1
        sty scsave
        ldy sf
        beq +
-       clc
        lda sacc
        adc sdel
        sta sacc
        lda sacc + 1
        adc sdel + 1
        sta sacc + 1
        dey
        bne -
+       ldy scsave
        rts

; nskip = the pads to leave out (a bit each): nidx = the nearest of the others to ccx, ccz (the
; first of equals), 255 if none is left
nearest lda #$ff
        sta nbest
        sta nidx
        ldx #NPADS - 1
nloop   lda nskip
        and bitlo,x
        bne nnext
        lda nskip + 1
        and bithi,x
        bne nnext
        jsr way
        cmp nbest
        beq ntake
        bcs nnext
ntake   sta nbest
        stx nidx
nnext   dex
        bpl nloop
        rts

; the way to pad X in cells, the short way round: ndx, ndz (signed); A = the larger of the two
way     lda pad_cx,x
        sec
        sbc ccx
        jsr short
        sta ndx
        jsr absa
        sta ntmp
        lda pad_cz,x
        sec
        sbc ccz
        jsr short
        sta ndz
        jsr absa
        cmp ntmp
        bcs +
        lda ntmp
+       rts
short   and #127
        cmp #64
        bcc +
        ora #$80
+       rts
absa    cmp #0
        bpl +
        eor #$ff
        clc
        adc #1
+       rts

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
        adc #BUF + CLIPTOP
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
        sta (BUF + CLIPTOP + mrow) * 256 + RADAR_W / 4 - 1
        sta (BUF + CLIPTOP + mrow) * 256 + RADAR_W / 4
        .next

        ldx m_target            ; dots towards the target
        bpl +
        rts
+       jsr way
        sta nfar
        ldy #0
dloop   lda radar_r,y           ; a dot short of the pad only
        sta ndr
        clc
        adc #1
        cmp nfar
        bcs +
        sty ndi
        jsr dot
        ldy ndi
+       iny
        cpy #3
        bne dloop
        lda nfar                ; and one on the pad if the radar shows it
        cmp #3
        bcc +
        cmp #RADAR_NEAR + 1
        bcs +
        sta ndr
        jsr dot
+       rts

; 2 x 2 pixels at ndr / nfar of the way ndx, ndz from the craft's place on the radar
dot     lda ndx
        jsr toward
        clc
        adc #RADAR_W / 2
        lsr a
        sta wptr
        lda ndz
        jsr toward
        eor #$ff
        sec
        adc #RADAR_J + BUF + CLIPTOP
        sta wptr + 1
        ldy #0
        lda #RADAR_DOT * $11
        sta (wptr),y
        inc wptr + 1
        sta (wptr),y
        rts

; A = the way along one axis (signed) -> that * ndr / nfar, rounded, with its sign
toward  sta nsign
        jsr absa
        ldy ndr
        jsr umul
        lda nfar
        lsr a
        clc
        adc prod
        sta prod
        bcc +
        inc prod + 1
+       ldx #0
-       sec
        lda prod
        sbc nfar
        tay
        lda prod + 1
        sbc #0
        bcc +
        sta prod + 1
        sty prod
        inx
        bne -
+       txa
        bit nsign
        bpl +
        eor #$ff
        clc
        adc #1
+       rts

wvalid  .byte 0                 ; 0: nothing in the window yet
wx      .word 0                 ; the height window's first column and row (9 bits)
wz      .word 0
nwx     .word 0
nwz     .word 0
wdx     .word 0
wdz     .word 0
wn      .byte 0
wline   .byte 0
wbase   .byte 0
radx    .byte 0                 ; the radar's left column and top row
radtop  .byte 0
radz    .byte 0
radcol  .byte 0
radodd  .byte 0

salong  .word 0                 ; strip: where it starts, which line it is
scross  .word 0
sdir    .byte 0
sline   .byte 0
sp0     .byte 0
sg      .byte 0
sgi     .byte 0
sf      .byte 0
sk      .byte 0
sh      .byte 0
scsave      .byte 0
stmp    .byte 0
sacc    .word 0
sdel    .word 0
vlo     .fill CPTS, 0
vhi     .fill CPTS, 0
pcross  .word 0
palong  .word 0
sd      .byte 0
se      .word 0
si      .byte 0

ccx     .byte 0                 ; the craft's cell, and the way from it to a pad
ccz     .byte 0
ndx     .byte 0
ndz     .byte 0
ntmp    .byte 0
nskip   .word 0
nbest   .byte 0
nidx    .byte 0
nfar    .byte 0
ndr     .byte 0
ndi     .byte 0
nsign   .byte 0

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
