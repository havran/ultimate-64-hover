; Test picture: every hires pixel its own colour, 320 x 152, by writing the border colour every
; 8 cycles of the 64 MHz turbo (7 before every eighth pixel: 8 pixels are 63 cycles). A still
; picture; nothing else runs.
;
; A byte holds two pixels, left in the low nibble. Three of four bytes are read with an absolute
; address whose high byte is patched for every row, the fourth from zero page, copied there between
; the lines: that is the one cycle less.
;
; Before the first line the program locks to the raster to the cycle: a wait loop alone leaves 0..6
; cycles of jitter, almost a hires pixel.
;
; Build:  python mega/gen_hires.py
;         64tass -a -q mega/hires.asm -o mega/hires.prg -l mega/hires.lbl
; phase ($39, 0..15, `python mega/run.py phase n`): the picture that many cycles earlier.

        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

zbuf    = $10           ; 40 bytes: the zero page bytes of the row
black   = $38
phase   = $39
vec     = $3a           ; 2 bytes
lcnt    = $3c

ROWS    = $2000         ; 152 rows, a page each
LINES   = 152
TOPLINE = 59            ; raster line of the first line
LINECYC = 3969
X0WAIT  = 1036          ; from the start of line TOPLINE (about) to the slide
LINEWAIT = 502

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

longdelay .macro        ; more than one delay's reach
        #delay (\1) / 3         ; (the argument is pasted as text)
        #delay (\1) / 3
        #delay (\1) - 2 * ((\1) / 3)
        .endm

start   sei
        .cerror start != $080d, "entry point moved"
        cld
        ldx #$ff
        txs
        lda #$35                ; all RAM except I/O
        sta $01
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        sta $d015
        sta black
        lda #8                  ; the middle of the range: the picture can move both ways
        sta phase
        lda #<rtionly
        sta $fffa
        sta $fffe
        lda #>rtionly
        sta $fffb
        sta $ffff
        lda #$0b                ; DEN = 0: the border is all over the screen, no badlines
        sta $d011
        lda #$8f                ; the Ultimate's 64 MHz
        sta $d031
        lda #1
        sta $d030

frame   lda #0
        sta lcnt
        lda #>slide
        sta vec + 1
        lda phase
        and #15
        clc
        adc #<slide
        sta vec
        lda #>ROWS
        jsr setrow

        ; lock: find the start of line TOPLINE - 4, then look again in the next three lines,
        ; 4, 2 and 1 cycles earlier each, and wait that much longer when the line has not begun yet
        ldy #TOPLINE - 5
-       lda $d011               ; (not line 256 + TOPLINE - 5, at the bottom)
        bmi -
        cpy $d012
        bne -
        iny                     ; and now the tight loop, 7 cycles a round
-       cpy $d012
        bne -
        #longdelay LINECYC - 12
        iny
        cpy $d012
        beq +                   ; 3 if it has begun, 2 + 5 if not: 4 cycles more
        nop
        bit $00
+       #longdelay LINECYC - 11
        iny
        cpy $d012
        beq +                   ; 3, or 2 + 3: 2 cycles more
        bit $00
+       #longdelay LINECYC - 10
        iny
        cpy $d012
        beq +                   ; 3, or 2 + 2: 1 cycle more
        nop
+       ; now 3 cycles after the start of line TOPLINE - 1, to the cycle
        #longdelay LINECYC + X0WAIT
        jmp (vec)

; 16 entries, one cycle apart: cmp #$c9 (2 cycles for 2 bytes), ending in cmp $ea or cmp #$c5 and nop
        .align 256
slide   .fill 16, $c9
        .byte $c5, $ea
        jmp line

rtionly rti

; patch the row whose page is in A into the line's code and fetch its zero page bytes
setrow
        .for b = 0, b < 160, b += 1
        .if b & 3
        sta line + (b / 4) * 47 + 11 + ((b & 3) - 1) * 12 + 2
        .else
        sta copy + (b / 4) * 5 + 2
        .fi
        .next
copy
        .for b = 0, b < 160, b += 4
        lda ROWS + b
        sta zbuf + b / 4
        .next
        rts

; ------------------------------------------------------------ one line of 320 pixels
        .align 256
line
        .for b = 0, b < 160, b += 1
        .if b & 3
        ldx ROWS + b            ; 4     (high byte patched)
        .else
        ldx zbuf + b / 4        ; 3     the pixel before is one cycle shorter
        .fi
        stx $d020               ; 4     left pixel
        lda hinib,x             ; 4
        sta $d020               ; 4     right pixel
        .next
line_end
        .cerror line_end - line != 40 * 47, "the code of a line changed its size"
        ldx black               ; 3     black 7 cycles after the last pixel
        stx $d020               ; 4
        inc lcnt                ; 5
        lda lcnt                ; 3
        cmp #LINES              ; 2
        bne +                   ; 3
        jmp frame
+       clc                     ; 2
        adc #>ROWS              ; 2
        ; as setrow, in line: 160 stores and 40 copies, 920 cycles
        .for b = 0, b < 160, b += 1
        .if b & 3
        sta line + (b / 4) * 47 + 11 + ((b & 3) - 1) * 12 + 2
        .else
        sta copy2 + (b / 4) * 5 + 2
        .fi
        .next
copy2
        .for b = 0, b < 160, b += 4
        lda ROWS + b
        sta zbuf + b / 4
        .next
        #delay LINEWAIT
        jmp line                ; 3

        .align 256
hinib   .for i = 0, i < 256, i += 1
        .byte i >> 4
        .next

        .cerror * > ROWS, "code overlaps the picture"
        * = ROWS
        .binary "hires.bin"
