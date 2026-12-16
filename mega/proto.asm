; Prototype: every pixel its own colour by racing the beam with the border colour ($D020).
; 160 x 100 pixels, 16 colours each, a pixel is two hires pixels wide and two raster lines high.
; Needs the Ultimate's turbo at 64 MHz ($D031 = $8F): a hires pixel is then 8 CPU cycles, the
; border colour is written once every 16 cycles (every fourth pixel after 15, as 8 hires pixels
; are 63 CPU cycles long). The display is switched off (DEN = 0), so the whole screen shows the
; border colour and there are no badlines. The CPU does nothing but write the colours for the 200
; lines of the picture; the rest of each frame is free (keys, parameters).
;
; Build:  64tass -a -q mega/proto.asm -o mega/proto.prg -l mega/proto.lbl
;
; Keys (tuning, the values are read by the tool from p_x0, p_line, p_frac):
;   A / D   picture 2 cycles left / right      W / S   line one cycle longer / shorter
;   E / Q   fraction of lines one cycle shorter +4 / -4        SPACE  default values
;
; Timing of one line (cycles at the CPU clock): 160 pixels 2520, the rest 47 or 46 + the delay D,
; so the line is 2567 + D long (one shorter in lines where the fraction adds a carry);
; p_line is that length. A VIC line is 63 * 63 = 3969 cycles for the CPU (measured on a real
; Ultimate by eye: with it the vertical edges are straight, with 3972.5 they lean).

        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

; zero page
ptr     = $fb           ; the row being shown: ptr (low byte 0), ptr + 1 = high byte
lcnt    = $fd           ; line 0 .. 199
facc    = $fe           ; fraction accumulator
nl      = $f7           ; delay loop count of the line delay
nx      = $f8           ; ... of the delay before the first line
pfrac   = $f9
dl      = $f5           ; 16 bit work: a delay in cycles
dh      = $f6
kk      = $f4

FIRST   = 51            ; the raster line the picture starts in (the top of the normal screen)
NCOL    = 160
BUF     = $4000         ; 100 rows of 256 bytes
LINEBASE = 2566         ; a line without the delay D is LINEBASE + 1 long (one less where the carry is set)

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
        sta $d01a               ; no raster interrupt
        sta $d015               ; no sprites
        lda #<rtionly
        sta $fffa
        sta $fffe
        lda #>rtionly
        sta $fffb
        sta $ffff
        lda #$0b                ; DEN = 0: the border is all over the screen, no badlines
        sta $d011
        lda #$8f                ; the Ultimate's 64 MHz (ignored on a stock C64)
        sta $d031
        lda #1
        sta $d030
        jsr defaults
        lda #0
        sta ptr
        sta facc

frame   jsr keys
        jsr calc
        lda #0
        sta lcnt
        lda ptrhi
        sta ptr + 1
        ldy #0
        ldx #FIRST - 2          ; first wait until we are close; $d012 alone would also match
-       lda $d011               ; line 256 + FIRST - 2, at the bottom of the frame
        bmi -
        cpx $d012
        bne -
        ldx #FIRST              ; and then for the line itself
-       cpx $d012
        bne -
        ldx nx                  ; the delay to the left edge of the picture
-       dex
        nop
        bne -
        jmp (vec0)
slide0  .fill 7, $ea
slide0e
; ------------------------------------------------------------ one line of 160 pixels
line
        .for i = 0, i < NCOL, i += 1
        lda (ptr),y             ; 5
        sta $d020               ; 4
        iny                     ; 2
        .if (i & 3) == 3
        nop                     ; 2 + 2 = 15
        nop
        .else
        nop                     ; 2 + 3 = 16
        bit $00
        .fi
        .next
        bit $00                 ; 3     black after the last pixel: the border right of the
        lda #0                  ; 2     picture and left of the next line must not keep its
        sta $d020               ; 4     colour (15 cycles after the last pixel, as between pixels)
        inc lcnt                ; 5
        ldx lcnt                ; 3
        lda ptrhi,x             ; 4
        sta ptr + 1             ; 3
        ldy #0                  ; 2
        cpx #200                ; 2
        beq fin                 ; 2
        lda facc                ; 3     the fraction: in some lines one cycle less
        clc                     ; 2
        adc pfrac               ; 3
        sta facc                ; 3
        bcc +                   ; 2 or 3
+       ldx nl                  ; 3
-       dex                     ; 2
        nop                     ; 2
        bne -                   ; 3, 2 at the end
        jmp (vec1)              ; 5
slide1  .fill 7, $ea
slide1e
        jmp line                ; 3
fin     lda #0
        sta $d020
        jmp frame

rtionly rti

; ------------------------------------------------------------ parameters
; the delay before the first line, the line length, and the fraction of short lines
defaults
        lda #<1056
        sta p_x0
        lda #>1056
        sta p_x0 + 1
        lda #<3969
        sta p_line
        lda #>3969
        sta p_line + 1
        lda #0
        sta p_frac
        rts

keys    lda #$fd                ; row 1: W = bit 1, A = bit 2, S = bit 5, E = bit 6
        sta $dc00
        lda $dc01
        sta k1
        lda #$fb                ; row 2: D = bit 2
        sta $dc00
        lda $dc01
        sta k2
        lda #$7f                ; row 7: SPACE = bit 4, Q = bit 6
        sta $dc00
        lda $dc01
        sta k7
        lda #$ff
        sta $dc00
        lda k1                  ; A: left
        and #4
        bne ka
        sec
        lda p_x0
        sbc #2
        sta p_x0
        bcs ka
        dec p_x0 + 1
ka      lda k2                  ; D: right
        and #4
        bne kd
        clc
        lda p_x0
        adc #2
        sta p_x0
        bcc kd
        inc p_x0 + 1
kd      lda k1                  ; W: longer
        and #2
        bne kw
        inc p_line
        bne kw
        inc p_line + 1
kw      lda k1                  ; S: shorter
        and #32
        bne ks
        lda p_line
        bne ks1
        dec p_line + 1
ks1     dec p_line
ks      lda k1                  ; E: more short lines
        and #64
        bne ke
        lda p_frac
        clc
        adc #4
        bcs ke
        sta p_frac
ke      lda k7                  ; Q: fewer
        and #64
        bne kq
        lda p_frac
        sec
        sbc #4
        bcc kq
        sta p_frac
kq      lda k7                  ; SPACE
        and #16
        bne ksp
        jsr defaults
ksp     lda p_frac
        sta pfrac
        rts

; D (dl, dh) cycles of delay = 7 * N + 7 + 2 * k with the loop `dex nop bne` (7 a round) and
; a slide of k nops: returns X = N, A = k
split   sec
        lda dl
        sbc #7
        sta dl
        lda dh
        sbc #0
        sta dh
        ldx #0
-       lda dh
        bne +
        lda dl
        cmp #7
        bcc ++
+       sec
        lda dl
        sbc #7
        sta dl
        lda dh
        sbc #0
        sta dh
        inx
        bne -
+       lda dl                  ; the rest 0 .. 6: an odd one is made even by one round less
        and #1
        beq +
        lda dl
        clc
        adc #7
        sta dl
        dex
+       lda dl
        lsr a
        rts

; the slide entry: vec = slide end - k
calc    lda p_x0                ; before the first line
        sta dl
        lda p_x0 + 1
        sta dh
        jsr split
        stx nx
        sta kk
        sec
        lda #<slide0e
        sbc kk
        sta vec0
        lda #>slide0e
        sbc #0
        sta vec0 + 1
        sec                     ; the line: p_line = LINEBASE + 1 + D (the carry lines one less)
        lda p_line
        sbc #<(LINEBASE + 1)
        sta dl
        lda p_line + 1
        sbc #>(LINEBASE + 1)
        sta dh
        jsr split
        stx nl
        sta kk
        sec
        lda #<slide1e
        sbc kk
        sta vec1
        lda #>slide1e
        sbc #0
        sta vec1 + 1
        rts

vec0    .word 0
vec1    .word 0
p_x0    .word 0
p_line  .word 0
p_frac  .byte 0
k1      .byte 0
k2      .byte 0
k7      .byte 0

        .align 256              ; so that the read does not cross a page (one cycle more)
ptrhi   .for i = 0, i < 201, i += 1
        .byte (BUF >> 8) + (i >> 1)
        .next

        * = BUF
        .binary "pattern.bin"
