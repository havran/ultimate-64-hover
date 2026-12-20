; The display and the renderer shared by wide.asm and land.asm: 320 x 152 hires pixels by racing
; the beam from a raster interrupt, one buffer, and rendering in two phases (see wide.asm).
;
; The including program defines BUF, SCRBOT, LINES, TOPLINE, LINECYC, X0WAIT, LINEWAIT, the zero
; page klcnt .. rowy, pnum and zbuf, the tables cnt, ppat0, oldmin, oldmax, the patterns
; (ppat0 + 256 * odd row + 64 * odd ends + number) and span_colour.

        .weak
ENGFILL = 1             ; 0: the program writes the span lists itself (tri.asm)
INNER   = 0             ; 1: rows yfull .. yend - 1 get the bytes innl .. 159 - innr drawn whole
FULLROWS = SCRBOT       ; clear_all leaves the rows from here on to the program
FULLFROM = 0            ; ... and the rows before this one
FIRSTROW = 0            ; the buffer's row on the picture's first line (LINES = SCRBOT - FIRSTROW)
TEXTMODE = 0            ; 1: the VIC's text above and under the picture, the picture in the window
PICREG  = $d020         ;    (the program sets it to $d021 and makes the screen)
        .endweak
zmin    = $24           ; phase 2: the bytes a row's spans reach
zmax    = $25

vic_regs .macro
        lda #$0b                ; DEN = 0: the border is all over the screen, no badlines
        sta $d011
        lda #0
        sta $d020
        sta $d015
.if TEXTMODE
        sta $d021
.fi
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #TOPLINE - 7 - FUELK
        sta $d012
        lda #1
        sta $d01a
        sta $d019
        .endm
.if !TEST && !IMAGE             ; (IMAGE: start_rest has it inline)
vic_init
        #vic_regs
        rts
.fi

; the buffer, BUF * 256 .. $cfff
clear_all
        lda #0
        sta p0
        tay
        lda #BUF + FULLFROM
        sta p0 + 1
        ldx #FULLROWS - FULLFROM
        tya
-       sta (p0),y
        iny
        bne -
        inc p0 + 1
        dex
        bne -
        rts

; ------------------------------------------------------------ phase 1
; empty span lists for the picture being prepared
reset_rows
        ldx #SCRBOT
-       lda #160
        sta cnt - 1,x
        dex
        bne -
        stx npoly               ; 0
        rts

; rows ymin .. ymax - 1, pixels left .. right - 1 of the walked polygon: append them to the rows' lists
.if ENGFILL
fill    jsr span_colour         ; pnum = the pattern's number (0 .. 63), carry set: leave it out
        bcc +
        rts
+
        lda #0
        sta p0
        ldx ymin
erow    lda left,x
        cmp right,x
        lda left + $100,x
        sbc right + $100,x
        bcc +
        jmp enext               ; nothing in this row
+       ldy cnt,x
        bne +
        jmp enext               ; the list is full
+       txa
        clc
        adc #BUF
        sta p0 + 1
        lda pnum
        sta pflags
        lda left + $100,x       ; first byte = left / 2, carry = an odd left end
        lsr a
        lda left,x
        ror a
        bcc +
        sta firstb
        lda pflags
        ora #$40
        sta pflags
        lda firstb
+       sta (p0),y
        iny
        lda right + $100,x      ; the byte after the last whole one = right / 2
        lsr a
        lda right,x
        ror a
        sta (p0),y
        iny
        bcc +
        lda pflags
        ora #$80
        sta pflags
+       lda pflags
        sta (p0),y
        iny
        tya
        sta cnt,x
enext   inx
        cpx ymax
        beq +
        jmp erow
+       rts
.fi

; ------------------------------------------------------------ phase 2
; A row: rub out what the last picture had in it, draw the spans, note from which byte to which
; they reached (oldmin, oldmax) for the next time. The spans are read at the row's own page.
show_picture
        ldx #0
rowl    stx fillrow
        lda #0
        sta p0
        txa
        clc
        adc #BUF
        sta p0 + 1
        sta rfirst + 2
        sta rend1 + 2
        sta rflags + 2
        txa
        and #1
        clc
        adc #>ppat0
        sta pe + 2
        lda oldmin,x
        cmp oldmax,x
        bcs cleared
.if INNER
        cpx yfull
        bcc rubold
        cpx yend
        bcs rubold
        lda innl,x              ; innr = 160 - the byte after the last one drawn whole
        clc
        adc innr,x
        bcs rubold
        cmp #160
        bcs rubold
        lda innl,x
        ; what the last picture had left of the bytes drawn over anyway
        cmp oldmax,x
        bcc +
        lda oldmax,x
+       sec
        sbc oldmin,x
        beq rright
        bcc rright
        ldy oldmin,x
        sty firstb
        jsr rub
rright  lda #160                ; and right of them
        sec
        sbc innr,x
        cmp oldmin,x
        bcs +
        lda oldmin,x
+       sta firstb
        lda oldmax,x
        sec
        sbc firstb
        beq cleared
        bcc cleared
        jsr rub
        jmp cleared
rubold  lda oldmin,x
.fi
        sta firstb
        lda oldmax,x
        sec
        sbc firstb
        jsr rub
cleared lda #255
        sta zmin
        lda #0
        sta zmax
        lda cnt,x
        cmp #160
        beq nextrow
        sta spend + 1           ; (0 after 32 spans)
        ldx #160
span
rflags  ldy $ff02,x             ; (the row's page patched in, here and below)
pe      lda ppat0,y             ; (page patched: even or odd rows)
        sta pat
rfirst  lda $ff00,x
        sta firstb
        cmp zmin
        bcs +
        sta zmin
+
rend1   lda $ff01,x             ; the byte after the last whole one
        cpy #$40
        bcs sodd
        cmp zmax
        bcc whole
        sta zmax
whole   sec
        sbc firstb
draw    tay
        lda centrylo,y
        sta cjsr + 1
        lda centryhi,y
        sta cjsr + 2
        ldy firstb
        lda pat
cjsr    jsr chain
sdone   inx
        inx
        inx
spend   cpx #0                  ; patched
        bne span
nextrow ldx fillrow
        lda zmin
        sta oldmin,x
        lda zmax
        sta oldmax,x
        inx
        cpx #SCRBOT
        beq +
        jmp rowl
+       rts

; A bytes (1 .. 160) from firstb on to 0; X is kept
rub     tay
        lda centrylo,y
        sta rubj + 1
        lda centryhi,y
        sta rubj + 2
        ldy firstb
        lda #0
rubj    jmp chain

; odd ends: Y = flags, A = the byte after the last whole one
sodd    cpy #$80
        bcc soddl
        cpy #$c0
        bcs sboth
        tay                     ; an odd right end only: the left pixel of that byte
        lda (p0),y
        eor pat
        and #$f0
        eor pat
        sta (p0),y
        sty lastb
        iny
        cpy zmax
        bcc srest
        sty zmax
        bcs srest
sboth   sta lastb               ; both ends odd
        tay
        lda (p0),y
        eor pat
        and #$f0
        eor pat
        sta (p0),y
        iny
        cpy zmax
        bcc sleft
        sty zmax
        bcs sleft
soddl   sta lastb
        cmp zmax                ; an odd left end only
        bcc sleft
        sta zmax
sleft   ldy firstb              ; only the right pixel of the first byte
        lda (p0),y
        eor pat
        and #$0f
        eor pat
        sta (p0),y
        inc firstb
srest   lda lastb
        sec
        sbc firstb
        beq +
        jmp draw
+       jmp sdone

; n bytes from (p0),y: enter at 160 - n entries before the end
chain
        .for i = 0, i < 160, i += 1
        sta (p0),y
        iny
        .next
chain_end
        rts
        .cerror chain_end - chain != 480, "chain entry size changed"

centrylo .byte <(chain_end - 3 * range(161))
centryhi .byte >(chain_end - 3 * range(161))

; ------------------------------------------------------------ the picture
; exactly \1 cycles (11 .. 1786), X = 0 afterwards
delay   .macro
        n = (\1 - 3) / 7
        r = \1 - 7 * n - 1      ; 2 .. 8
        ldx #n
top     dex
        nop
        bne top
        .cerror (>top) != (>*), "the delay loop crosses a page"
        .if r == 2
        nop
        .elsif r == 3
        bit $00
        .elsif r == 4
        .fill 2, $ea
        .elsif r == 5
        nop
        bit $00
        .elsif r == 6
        .fill 3, $ea
        .elsif r == 7
        .fill 2, $ea
        bit $00
        .else
        .fill 4, $ea
        .fi
        .endm

        .weak
FUELH   = 0                     ; no fuel bar above the picture (land.asm has one)
FUELK   = 0
FBAR    = 0
FBARN   = 0
        .endweak

longdelay .macro
a       #delay (\1) / 3         ; (the argument is pasted as text)
b       #delay (\1) / 3
c       #delay (\1) - 2 * ((\1) / 3)
        .endm

; hole_a .. hole_d: where the page alignment below leaves room, a program may keep variables
hole_a
        .dsection sc_hole_a
        .cerror (* - 1) >> 8 != hole_a >> 8, "sc_hole_a does not fit its hole"
; the pause at the end of a line, in its own page so that its branch never crosses one
        .align 256
line_wait
        #delay LINEWAIT + 920 - 12 - 6 - ROWCYC     ; (LINEWAIT counts a setup of 920 cycles) less its own
                                ; jsr and rts, and setrow's jsr
        rts

        .align 32
irq     pha
        txa
        pha
        tya
        pha
        lda $01                 ; the program may have RAM where the I/O is
        pha
        lda #$35
        sta $01
        lda black               ; no bar while the interrupt waits for the picture's first line
        sta $d020
.if TEXTMODE
        sta $d021
        lda #$18 | (TOPLINE & 7)        ; no bad line while the interrupt locks: no line above the
        sta $d011                       ; picture matches the picture's first one
.fi
        inc vbl
        lda #0
        sta klcnt
        lda #>slide
        sta kvec + 1
        lda phase
        and #15
        clc
        adc #<slide
        sta kvec
        lda #BUF + FIRSTROW
        jsr setrow

        ; lock to the raster to the cycle (hires.asm)
        ldy #TOPLINE - 5 - FUELK
-       lda $d011
        bmi -
        cpy $d012
        bne -
        iny
-       cpy $d012
        bne -
lk1     #longdelay LINECYC - 12         ; (lk*: start.asm adds to the waits for NTSC)
        iny
        cpy $d012
        beq +
        nop
        bit $00
+
lk2     #longdelay LINECYC - 11
        iny
        cpy $d012
        beq +
        bit $00
+
lk3     #longdelay LINECYC - 10
        iny
        cpy $d012
        beq +
        nop
+
.if FUELH
; the fuel bar: FUELH lines, FUELK lines above the picture. FBAR's FBARN cells of 4 pixels, the last
; one black. Every line takes LINECYC, and the whole bar FUELK lines: the picture stays where it was
        #longdelay LINECYC + X0WAIT - 2
        ldy #FUELH              ; 2
fbline   ldx #0                  ; 2
fbseg    lda FBAR,x              ; 4
        sta $d020               ; 4
        .fill 7, $ea            ; 14
        bit $00                 ; 3
        inx                     ; 2
        cpx #FBARN              ; 2
        bne fbseg                ; 3 (2 at the end): 32 cycles a cell
        .cerror (>fbseg) != (>*), "the fuel bar's cells cross a page"
        #longdelay LINECYC - (32 * FBARN + 1) - 5
        dey                     ; 2
        bne fbline               ; 3
        .cerror (>fbline) != (>*), "the fuel bar's lines cross a page"
        ldy #FUELK - FUELH      ; 2
fbgap    #longdelay LINECYC - 5
        dey                     ; 2
        bne fbgap                ; 3
        .cerror (>fbgap) != (>*), "the gap under the fuel bar crosses a page"
.else
.if TEXTMODE
        ; A bad line stops the CPU for a moment, which would shift the rows. None happens if the
        ; vertical scroll never matches the line: the interrupt moves it away as it starts, here,
        ; on the line before the picture, and at the end of every picture line it is set two lines
        ; ahead. The VIC then shows idle graphics ($3fff = 0: the background), and the text goes on
        ; where it stopped, on the first line under the picture that ends in 3 (mod 8).
        .cerror (TOPLINE & 7) == 4 || (TOPLINE & 7) == 5, "the scroll values do not fit"
        .cerror ((TOPLINE + LINES - 1) & 7) == 3 || ((TOPLINE + LINES) & 7) == 4, "the scroll values do not fit"
        lda #$1c
        sta $d011
lkx     #longdelay LINECYC + X0WAIT - 6
.else
        #longdelay LINECYC + X0WAIT
.fi
.fi
        jmp (kvec)

hole_b
        .dsection sc_hole_b
        .cerror (* - 1) >> 8 != hole_b >> 8, "sc_hole_b does not fit its hole"
        .align 256
slide   .fill 16, $c9
        .byte $c5, $ea
        jmp line

; patch the line's code to the row at page A and fetch its zero page bytes: ROWCYC cycles with its rts
ROWCYC  = 2 + 16 + 4 + 5 * (24 * 5 + 11) - 1 + 4 + 10 * 45 - 1 + 6
setrow  tay                     ; 2
        .for j = 0, j < 4, j += 1
        sta copy + j * 5 + 2    ; 4 each: the copy loop's reads
        .next
        ldx #4 * 47             ; 2     the 40 groups of eight pixels, every fifth
        sec                     ; 2     (it stays set until X falls below 0)
srline  tya                     ; 2
        .for g = 0, g < 8, g += 1
        .for j = 0, j < 3, j += 1
        sta line + g * 5 * 47 + 11 + j * 12 + 2,x       ; 5 each
        .next
        .next
        txa                     ; 2
        sbc #47                 ; 2
        tax                     ; 2
        bcs srline              ; 3
        .cerror (>srline) != (>*), "the loop over the line's code crosses a page"
        ldx #9                  ; 2
        ldy #36                 ; 2
copy
        .for j = 0, j < 4, j += 1
        lda BUF * 256 + j * 40,y        ; 4     (high byte patched; no page is crossed)
        sta zbuf + j * 10,x     ; 4
        .next
        dey                     ; 2 each
        dey
        dey
        dey
        dex                     ; 2
        bpl copy                ; 3
        .cerror (>copy) != (>*), "the loop over the zero page bytes crosses a page"
        rts                     ; 6

; one line of 320 pixels: 8 cycles a pixel, 7 before every eighth (hires.asm)
hole_c
        .dsection sc_hole_c
        .cerror (* - 1) >> 8 != hole_c >> 8, "sc_hole_c does not fit its hole"
        .align 256
line
        .for b = 0, b < 160, b += 1
        .if b & 3
        ldx BUF * 256 + b       ; 4     (high byte patched)
        .else
        ldx zbuf + b / 4        ; 3
        .fi
        stx PICREG              ; 4     left pixel
        lda hinib,x             ; 4
        sta PICREG              ; 4     right pixel
        .next
line_end
        .cerror line_end - line != 40 * 47, "the code of a line changed its size"
        ldx black               ; 3
        stx $d020               ; 4
        inc klcnt               ; 5
        lda klcnt               ; 3
.if TEXTMODE
        and #7                  ; 2     half a turn away from the lines to come
        eor #$1c                ; 2
        sta $d011               ; 4
        lda klcnt               ; 3     (LINEWAIT is this much shorter)
.fi
        cmp #LINES              ; 2
        bne +                   ; 3
        jmp kdone
+       clc                     ; 2
        adc #BUF + FIRSTROW     ; 2
        jsr setrow              ; 6 + ROWCYC cycles
        jsr line_wait           ; the rest of the line
        jmp line                ; 3

kdone   lda #1                  ; only now: see ships.asm
        sta $d019
.if TEXTMODE
        lda black
        sta $d021
        lda #$1b                ; bad lines again: the next text row starts on the next line
        sta $d011
.fi
        lda barnow
        sta $d020
        pla
        sta $01
        pla
        tay
        pla
        tax
        pla
        rti

hole_d
        .dsection sc_hole_d
        .cerror (* - 1) >> 8 != hole_d >> 8, "sc_hole_d does not fit its hole"
        .align 256
hinib   .for i = 0, i < 256, i += 1
        .byte i >> 4
        .next
