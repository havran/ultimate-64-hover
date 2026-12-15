; Experiment: does a sprite show twice in one raster line when its X register is rewritten
; in the middle of the line? One hires sprite on an empty text screen. Badlines would steal about
; 40 cycles every 8th line, so DEN is off while line $30 passes (no badlines in the frame).
;
; In each of the sprite's 21 lines: wait for the line, write X1, count a fixed delay (N x 5 cycles),
; write X2 = X1 + 48. The two positions move across the line from one sprite line to the next, so
; some line has its X2 write just after the first image is out and before X2 is reached: if the
; picture shows two images in such a line, one hardware sprite can be shown twice in a line.
;
; 64tass -a -q vice/xsplit.asm -o build/xsplit.prg ; run: python vice/run_xsplit.py

YS      = 100                   ; the sprite shows the raster lines YS + 1 .. YS + 21
NLINES  = 21
cur     = $fb

        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

        * = $080d
start   sei
        lda #$2f
        sta $00
        lda #$35
        sta $01
        lda #$7f                ; no CIA interrupts
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        lda #$1b                ; display on: the border covers sprites, so the sprite must be inside the window
        sta $d011
        lda #$08
        sta $d016
        lda #$14
        sta $d018
        lda #0
        sta $d020
        sta $d021
        sta $d010
        sta $d017
        sta $d01b
        sta $d01c
        sta $d01d
        lda #36                 ; sprite data at $0900
        sta $07f8
        lda #1
        sta $d015
        sta $d027
        lda #24
        sta $d000
        lda #YS
        sta $d001
frame   lda #40                 ; DEN off while line $30 passes: no badlines in this frame (the cycles are the
-       cmp $d012               ; same in every line); then on again before line 51 opens the border
        bne -
        lda #$0b
        sta $d011
        lda #50
-       cmp $d012
        bne -
        lda #$1b
        sta $d011
        ldy #0
line    tya
        clc
        adc #YS + 1
        sta cur
wait    lda $d012
        cmp cur
        bne wait
        lda x1tab,y
        sta $d000               ; the first image's position
        ldx x2tab,y
        lda #N                  ; N x 5 cycles later (the same in every line) the second position
-       sbc #1
        bne -
        stx $d000
        iny
        cpy #NLINES
        bne line
        jmp frame

; the two positions in each line: they move across the line, the write stays at the same time
x1tab   .for i in range(NLINES)
        .byte 24 + 9 * i
        .next
x2tab   .for i in range(NLINES)
        .byte 24 + 9 * i + 48
        .next

        * = $0900
        .for r in range(21)     ; the row's own mark: byte 1 has one pixel, byte 2 the right quarter
        .byte $ff, 1 << (r % 8), $0f
        .next
