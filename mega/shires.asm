; The 3D ship scene in 256 x 152 hires pixels, 16 colours, shown by racing the beam (hires.asm) from a
; raster interrupt and rendered into the other buffer in the rest of the time. The window is 32
; black pixels narrower on each side than the normal screen: a row is 128 bytes and x fits a byte.
;
; A picture stays for at least `hold` video frames ($16: 1 = as fast as it renders, up to 50 a
; second; 2 = 25 a second).
;
; Spec: mega/ref_shires.py, check: mega/test_shires.py.
;
; Build:  python mega/gen_shires.py
;         64tass -a -q mega/shires.asm -o mega/shires.prg -l mega/shires.lbl   (-D TEST=1: harness)
;
; Memory: code and tables $0801-$37ff, buffers $3800 and $8400 (19 KB each, up to $cfff), slope
; table $e000, 2 KB of tables $f000 (copied there at the start, before the buffers are cleared),
; left/right and the extents of what was drawn $0200-$07ff.

        .weak
TEST    = 0
NOBJ    = 5
STOPAT  = -1
        .endweak

VIEWER  = 0
COLOR   = 0
FLY     = 0
OCCLUDE = 0
BOOT    = 0
SHOWFPS = 0
TURBO   = $8f
HIRES   = 1
SCRW    = 255           ; x of the spans: 0 .. 255, the right end excluded
SCRBOT  = 152           ; rows
QTAB    = $e000

LINES   = SCRBOT
TOPLINE = 59            ; raster line of the picture's first line
LINECYC = 3969
X0WAIT  = 1288          ; hires.asm's 1036 and 32 pixels further right
LINEWAIT = 1181         ; what a line of 256 pixels and its bookkeeping leave
BUF_A   = $38           ; high bytes of the two buffers, 152 rows of 128 bytes
BUF_B   = $84

klcnt   = $10           ; the interrupt's line
kfront  = $11           ; the buffer it shows
front   = $12           ; the buffer to show next
barcol  = $13           ; 0: nothing; a colour: the border around the picture while rendering
barnow  = $14
black   = $15
hold    = $16
shown   = $17           ; video frames the picture on the screen has had
phase   = $18           ; 0 .. 15: the picture this many cycles earlier
kvec    = $19           ; 2 bytes
zbuf    = $e0           ; 32 bytes: the zero page bytes of the line's row

left    = $0600         ; per row: the span of the polygon being filled
right   = $0700
EXT_A   = $02           ; pages: first and last pixel drawn per row, buffer A ($0200, $0300)
EXT_B   = $04           ; and buffer B

        .include "../lib/zp.asm"
        .include "../lib/init.asm"
        jsr copy_high
        jsr qtab_init
        jsr clear_all
        ldx #0
        lda #255
-       sta EXT_A * 256,x
        sta EXT_B * 256,x
        inx
        bne -
        lda #0
-       sta (EXT_A + 1) * 256,x
        sta (EXT_B + 1) * 256,x
        inx
        bne -
        sta barcol
        sta barnow
        sta black
        sta nosync
        sta vbl
        sta shown
        lda #1
        sta hold
        lda #8
        sta phase
        lda #BUF_B              ; draw into B while A (empty) is shown
        sta backhi
        lda #BUF_A
        sta front
        sta kfront
        jsr select_extents
.if !TEST
        cli
.fi

main_loop
.if !TEST
        lda barcol
        sta barnow
        sta $d020
.fi
        jsr clear_dirty
        jsr draw_scene
.if !TEST
        lda #0
        sta barnow
        sta $d020
        lda nosync              ; 1: do not wait, count how fast it renders
        bne publish
-       lda front               ; the picture before this one must have been on the screen
        cmp kfront
        bne -
-       lda shown               ; for hold video frames
        cmp hold
        bcc -
publish
.fi
        lda backhi
        sta front
frame_done
.if STOPAT >= 0
        lda framecnt
        cmp #STOPAT
        bne +
halt    jmp halt
+
.fi
        lda backhi
        eor #BUF_A ^ BUF_B
        sta backhi
        jsr select_extents
        inc framecnt
        jmp main_loop

rtionly rti

.if !TEST
vic_init
        lda #$0b                ; DEN = 0: the border is all over the screen, no badlines
        sta $d011
        lda #0
        sta $d020
        sta $d015
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #TOPLINE - 7
        sta $d012
        lda #1
        sta $d01a
        sta $d019
        rts
.fi

; the tables that live at $f000
copy_high
        ldx #0
-
        .for page = 0, page < 8, page += 1
        lda high_load + page * 256,x
        sta $f000 + page * 256,x
        .next
        inx
        bne -
        rts

; both buffers, $3800 .. $cfff
clear_all
        lda #0
        sta p0
        tay
        lda #BUF_A
        sta p0 + 1
        ldx #2 * SCRBOT / 2
        tya
-       sta (p0),y
        iny
        bne -
        inc p0 + 1
        dex
        bne -
        rts

; point the fill and the clear at the back buffer's extents
select_extents
        lda #EXT_A
        bit backhi
        bpl +
        lda #EXT_B
+       sta fm1 + 2
        sta fm2 + 2
        sta cd_min + 2
        sta cd_min2 + 2
        clc
        adc #1
        sta fm3 + 2
        sta fm4 + 2
        sta cd_max + 2
        sta cd_max2 + 2
        sta cd_max3 + 2
        rts

; rub out what was drawn into the back buffer two pictures ago
clear_dirty
        ldx #0
cd_loop
cd_min  lda EXT_A * 256,x       ; (pages patched)
cd_max  cmp (EXT_A + 1) * 256,x
        bcs cd_next             ; nothing in this row
        lsr a
        sta first
        lda rlo,x
        sta p0
        txa
        lsr a
        clc
        adc backhi
        sta p0 + 1
cd_max2 lda (EXT_A + 1) * 256,x
        lsr a
        adc #0                  ; the byte after the last one drawn
        sec
        sbc first
        tay
        lda centrylo,y
        sta djsr + 1
        lda centryhi,y
        sta djsr + 2
        ldy first
        lda #0
djsr    jsr chain
        lda #255
cd_min2 sta EXT_A * 256,x
        lda #0
cd_max3 sta (EXT_A + 1) * 256,x
cd_next inx
        cpx #SCRBOT
        bne cd_loop
        rts

; ------------------------------------------------------------ span fill
; rows ymin .. ymax - 1, pixels left .. right - 1, two pixels a byte, a checkerboard of two colours
fill    ldx fidx
        lda face_parent,x
        bmi hull
        lda #8 * 16
        bne mix
hull    lda obj
        asl a
        asl a
        asl a
        asl a
mix     ora level
        tay
        lda cpat0,y
        sta pat0
        lda cpat1,y
        sta pat0 + 1
        ldx ymin
frow    lda left,x
        cmp right,x
        bcc +
        jmp fnext
+
fm1     cmp EXT_A * 256,x       ; note what this buffer has in the row (pages patched)
        bcs +
fm2     sta EXT_A * 256,x
+       lda right,x
fm3     cmp (EXT_A + 1) * 256,x
        bcc +
fm4     sta (EXT_A + 1) * 256,x
+       lda rlo,x
        sta p0
        txa
        lsr a
        clc
        adc backhi
        sta p0 + 1
        txa
        and #1
        tay
        lda pat0,y
        sta pat
        lda left,x
        lsr a
        tay
        bcc leven
        lda (p0),y              ; an odd left edge: only the right pixel of this byte
        eor pat
        and #$0f
        eor pat
        sta (p0),y
        iny
leven   sty first               ; the first whole byte
        lda right,x
        lsr a
        bcc reven
        tay
        lda (p0),y              ; an odd right edge: only the left pixel of that byte
        eor pat
        and #$f0
        eor pat
        sta (p0),y
        tya
reven   sec
        sbc first
        beq fnext
        tay
        lda centrylo,y
        sta cjsr + 1
        lda centryhi,y
        sta cjsr + 2
        ldy first
        lda pat
cjsr    jsr chain
fnext   inx
        cpx ymax
        beq +
        jmp frow
+       rts

; n bytes from (p0),y: enter at 128 - n entries before the end
chain
        .for i = 0, i < 128, i += 1
        sta (p0),y
        iny
        .next
chain_end
        rts
        .cerror chain_end - chain != 384, "chain entry size changed"

centrylo .byte <(chain_end - 3 * range(129))
centryhi .byte >(chain_end - 3 * range(129))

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

longdelay .macro
        #delay (\1) / 3         ; (the argument is pasted as text)
        #delay (\1) / 3
        #delay (\1) - 2 * ((\1) / 3)
        .endm

; the pause at the end of a line, in its own page so that its branch never crosses one
        .align 256
line_wait
        #delay LINEWAIT - 12    ; less the jsr and the rts
        rts

        .align 32
irq     pha
        txa
        pha
        tya
        pha
        inc vbl
        lda front               ; a new picture?
        cmp kfront
        beq +
        sta kfront
        lda #0
        sta shown
+       lda shown
        cmp #200
        bcs +
        inc shown
+       lda #0
        sta klcnt
        lda #>slide
        sta kvec + 1
        lda phase
        and #15
        clc
        adc #<slide
        sta kvec
        ldy #0                  ; row 0
        lda kfront
        jsr setrow

        ; lock to the raster to the cycle (hires.asm)
        ldy #TOPLINE - 5
-       lda $d011
        bmi -
        cpy $d012
        bne -
        iny
-       cpy $d012
        bne -
        #longdelay LINECYC - 12
        iny
        cpy $d012
        beq +
        nop
        bit $00
+       #longdelay LINECYC - 11
        iny
        cpy $d012
        beq +
        bit $00
+       #longdelay LINECYC - 10
        iny
        cpy $d012
        beq +
        nop
+       #longdelay LINECYC + X0WAIT - 2
        ldy #0                  ; row 0 starts at the page's start
        jmp (kvec)

        .align 256
slide   .fill 16, $c9
        .byte $c5, $ea
        jmp line

; patch the line's code to the row at page A, low byte Y, and fetch its zero page bytes
setrow
        .for b = 0, b < 128, b += 1
        .if b & 3
        sta line + (b / 4) * 47 + 11 + ((b & 3) - 1) * 12 + 2
        .else
        sta copy + (b / 4) * 5 + 2
        .fi
        .next
copy
        .for b = 0, b < 128, b += 4
        lda $ff00 + b,y
        sta zbuf + b / 4
        .next
        rts

; one line of 256 pixels: 8 cycles a pixel, 7 before every eighth
        .align 256
line
        .for b = 0, b < 128, b += 1
        .if b & 3
        ldx $ff00 + b,y         ; 4     (high byte patched; Y = the row's low byte, no page crossing)
        .else
        ldx zbuf + b / 4        ; 3
        .fi
        stx $d020               ; 4     left pixel
        lda hinib,x             ; 4
        sta $d020               ; 4     right pixel
        .next
line_end
        .cerror line_end - line != 32 * 47, "the code of a line changed its size"
        ldx black               ; 3
        stx $d020               ; 4
        inc klcnt               ; 5
        ldx klcnt               ; 3
        cpx #LINES              ; 2
        bne +                   ; 3
        jmp kdone
+       txa                     ; 2
        lsr a                   ; 2     two rows a page
        clc                     ; 2
        adc kfront              ; 3
        .for b = 0, b < 128, b += 1
        .if b & 3
        sta line + (b / 4) * 47 + 11 + ((b & 3) - 1) * 12 + 2
        .else
        sta copy2 + (b / 4) * 5 + 2
        .fi
        .next
        ldy rlo,x               ; 4
copy2
        .for b = 0, b < 128, b += 4
        lda $ff00 + b,y
        sta zbuf + b / 4
        .next
        jsr line_wait           ; LINEWAIT cycles
        jmp line                ; 3

kdone   lda #1                  ; only now: see ships.asm
        sta $d019
        lda barnow
        sta $d020
        pla
        tay
        pla
        tax
        pla
        rti

        .align 256
hinib   .for i = 0, i < 256, i += 1
        .byte i >> 4
        .next
rlo     .byte <(range(SCRBOT) * 128)    ; a page's start: the read in the line takes 4 cycles

        .include "../lib/matrix.asm"
        .include "../lib/math.asm"
        .include "../scene.asm"
        .include "../poly16.asm"

objzlo  .fill MAXOBJ
objzhi  .fill MAXOBJ
order   .fill MAXOBJ
facelvl .fill NFACE, 0
vused   .fill NVERT, 0
scrxlo  .fill NVERT
scrxhi  .fill NVERT
scrylo  .fill NVERT
scryhi  .fill NVERT

        .include "shires.inc"

high_load                       ; may reach into buffer A: copied before it is cleared
        .cerror * > BUF_A * 256, "code and tables overlap buffer A"
        .logical $f000
        .include "shires_hi.inc"
        .cerror * != $f800, "copy_high copies 2 KB"
        .here
