; The victory scene: the player's craft, large and in detail, turns over moving stars on the whole screen,
; borders included. A program of its own for now. Spec: mega/ref_victory.py, check: mega/test_victory.py.
;
; The VIC's display is off (DEN = 0), so the border covers the screen and there are no bad lines; a raster
; interrupt writes $d020 in step with the beam: 384 pixels of 8 cycles a line, 16 colours. A row of the
; picture is shown on two raster lines: 128 rows on PAL's lines 23 .. 278, in NTSC the middle 104 on 47 .. 254.
; Two buffers; the 3D runs in the lines that are left (about 50 a video frame).
;
; A buffer goes by columns: byte b (two pixels, the left one in the low half) of row y is at b * 128 + y.
; So the display reads `ldx abs,y` with the row in Y, and nothing is patched between two lines. A span is a
; run of `sta abs,y`, entered at its first byte and cut off by an rts at its end.
;
; Build:  python mega/gen_victory.py
;         64tass -a -q mega/victory.asm -o mega/victory.prg -l mega/victory.lbl      (-D TEST=1: harness)
;
; Memory: $0200 the points, $0400 a polygon's sides, $0600 what the buffers hold (from, to for each row),
; $0801 code, $1000 and $7000 the buffers, $d000 tables (RAM under the I/O), $e000 tables, display, code.

        .weak
TEST    = 0
GAME    = 0                     ; 1: a part of the game (land.asm's scene_go): SPACE or fire ends it
        .endweak
DOT3    = 0

BUFA    = $10                   ; high bytes of the buffers, 192 columns of 128 bytes each
BUFB    = $70
COLS    = 192
LINECYC = 3969                  ; a raster line of PAL: 63 cycles of 63 CPU cycles; NTSC's has 126 more
PALTOP  = 23                    ; the picture's first line
NTSCTOP = 47
NROW0   = 12                    ; NTSC's first row and the one after the last
NROW1   = 116
X0WAIT  = 800                   ; cycles from seeing the first line to the first pixel

; zero page
r0      = $02
r1      = $04
prod    = $06
sm_a    = $08
sm_b    = $09
sm_sign = $0a
mx      = $0b                   ; the matrix: x by x, z; y by x, y, z; z by x, y, z; the light: 11 bytes
pt      = $16
tx      = $18
ty      = $19
tr      = $1a
far     = $1b
tick    = $1c
lev     = $1e
p       = $1f
q       = $21
c       = $23                   ; a span: its first byte, the one after its last whole byte
d       = $24
cur     = $25                   ; the row's two pixels
patx    = $26
bufhi   = $27                   ; the buffer drawn into, its chain of stores, its rows' extents
boff    = $28
xmin    = $29
xmax    = $2b
back    = $2d
fi      = $2e
rend    = $2f
oi      = $30
want    = $31
pv      = $32                   ; 7 bytes: the polygon's points
e       = $39
side    = $3a
ey0     = $3b
ey1     = $3c
ymin    = $3d
ymax    = $3e
xa      = $3f
dx      = $41
sl      = $43
rl      = $45
rh      = $46
dneg    = $47
pate    = $48
soff    = $49                   ; 3 bytes
yaw     = $4c
pitch   = $4d
key     = $4e
t       = $4f
acc     = $50                   ; 2 bytes: lib/math.asm's
; the display's
kl      = $60                   ; twice the row + the line of it
kend    = $61
kfirst  = $62
vbl     = $63                   ; 2 bytes: video frames
ready   = $65                   ; 1: the buffer drawn waits to be shown
shown   = $66
hb      = $67
lp      = $68
cp_     = $6a
pics    = $6c                   ; 2 bytes: pictures shown
speed   = $6e
zbuf    = $c0                   ; 48 bytes: every fourth byte of the row

; arrays
pxlo    = $0200
pxhi    = $0300
lhi     = $0400                 ; the sides of a polygon for each row: bytes 8.8
llo     = $0480
rhi     = $0500
rlo     = $0580
ext     = $0600                 ; from, to (buffer A), from, to (buffer B)

        * = $0801
        .word (+), 2026
        .null $9e, "2061"
+       .word 0

start   sei
        .cerror start != $080d, "entry point moved"
        cld
        ldx #$ff
        txs
        lda #$35
        sta $01
        lda #$7f
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #$0b                ; the border all over the screen
        sta $d011
        lda #0
        sta $d01a
        sta $d015
        sta $d020
        sta $d021
        lda #$34                ; what lives from $d000 on
        sta $01
        ldx #0
copyp   lda high_load,x
copyq   sta $d000,x
        inx
        bne copyp
        inc copyp + 2
        inc copyq + 2
        bne copyp
        jsr init
        lda #$35
        sta $01
.if !TEST
        jsr machine
        cli
.fi

main_loop
.if GAME
        lda #$7f                ; SPACE, or the button of the joystick in port 2, once it has been up
        sta $dc00
        lda $dc01
        and $dc00
        and #$10
        beq +
        sta armed
        bne gon
+       lda armed
        beq gon
        sei                     ; dark, and back to the game
        lda #$35
        sta $01
        lda #0
        sta $d01a
        sta $d020
        jmp $0100               ; (land.asm put it there)
armed   .byte 0
gon
.fi
.if !TEST
-       lda vbl + 1
        ldx vbl
        cmp vbl + 1
        bne -
        sta tick + 1
        stx tick
.fi
        lda #$34                ; RAM everywhere: the tables are under the I/O
        sta $01
        jsr angles
        jsr matrix
        jsr points
        jsr facing
        jsr sort
-       lda ready               ; until the other buffer is on the screen
        bne -
draw_start
        jsr clear
        jsr stars
        jsr ship
draw_done
        inc pics
        bne +
        inc pics + 1
+       lda back
        eor #1
        sta back
        jsr setback
        inc ready
        lda #$35
        sta $01
        jmp main_loop

; the buffer to draw into
setback ldx back
        lda bufs,x
        sta bufhi
        lda chains,x
        sta boff
        txa
        clc
        adc #>ext
        sta xmin + 1
        sta xmax + 1
        lda #0
        sta xmin
        lda #$80
        sta xmax
        rts
bufs    .byte BUFA, BUFB
chains  .byte 0, >(chainb - chaina)

; ------------------------------------------------------------ where the craft is at the tick
angles  lda #0                  ; far = 120 - tick, at least 0
        ldx tick + 1
        bne +
        lda #120
        sec
        sbc tick
        bcs +
        lda #0
+       sta far
        lda tick
        sta yaw
        asl a                   ; 3 * tick >> 2, its low byte
        sta r0
        lda tick + 1
        rol a
        sta r0 + 1
        clc
        lda r0
        adc tick
        sta r0
        lda r0 + 1
        adc tick + 1
        lsr a
        ror r0
        lsr a
        ror r0
        ldx r0
        lda sintab,x
        ldy #40
        jsr smul
        lda prod + 1
        sta pitch
        rts

; signed A * Y >> 7 -> A
mul7    jsr smul
        lda prod
        asl a
        lda prod + 1
        rol a
        rts

neg     eor #$ff
        clc
        adc #1
        rts

; the matrix, the light seen from the model, and all of it into the multiplications
matrix  ldx yaw
        lda sintab,x
        sta mx + 1
        txa
        clc
        adc #64
        tax
        lda sintab,x
        sta mx
        ldx pitch
        lda sintab,x
        sta mx + 6
        txa
        clc
        adc #64
        tax
        lda sintab,x
        sta mx + 3
        lda mx + 6              ; y by x: sin pitch * sin yaw
        ldy mx + 1
        jsr mul7
        sta mx + 2
        lda mx
        jsr neg
        ldy mx + 6
        jsr mul7
        sta mx + 4
        lda mx + 1
        jsr neg
        ldy mx + 3
        jsr mul7
        sta mx + 5
        lda mx
        ldy mx + 3
        jsr mul7
        sta mx + 7
        ldx #2                  ; the light
light   lda #0
        sta r0
        sta r0 + 1
        cpx #1
        beq +                   ; (x by y is 0)
        ldy lcol,x
        lda mx,y
        ldy #<LIGHTX
        jsr smuladd
+       lda mx + 2,x
        ldy #<LIGHTY
        jsr smuladd
        lda mx + 5,x
        ldy #<LIGHTZ
        jsr smuladd
        lda r0
        asl a
        lda r0 + 1
        rol a
        sta mx + 8,x
        dex
        bpl light

        ldx #NTERM - 1          ; the elements into the table reads of their terms
-       lda termlo,x
        sta pt
        lda termhi,x
        sta pt + 1
        ldy termel,x
        lda mx,y
        eor #$7f                ; 127 - m = 255 - (m + 128)
        ldy #t0.dl - t0.sl + 1
        sta (pt),y
        ldy #t0.dh - t0.sl + 1
        sta (pt),y
        eor #$ff                ; m + 128 ...
        sec
        sbc #1                  ; ... less 1
        ldy #1
        sta (pt),y
        ldy #t0.sh - t0.sl + 1
        sta (pt),y
        dex
        bpl -
        rts
lcol    .byte 0, 0, 1

smuladd jsr smul
        clc
        lda r0
        adc prod
        sta r0
        lda r0 + 1
        adc prod + 1
        sta r0 + 1
        rts

NTERM   = 14
terms   = (t0.sl, t1.sl, t2.sl, t3.sl, t4.sl, t5.sl, t6.sl, t7.sl, n0.sl, n1.sl, n2.sl, l0.sl, l1.sl, l2.sl)
termlo  .byte <terms
termhi  .byte >terms
termel  .byte 0, 1, 2, 3, 4, 5, 6, 7, 5, 6, 7, 8, 9, 10

; a matrix element times the value Y - 128 -> \1: ((m + v)^2 - (v - m)^2) / 4
cterm   .macro
        sec
sl      lda negsqlo,y
dl      sbc negsqlo,y
        sta \1
sh      lda negsqhi,y
dh      sbc negsqhi,y
        sta \1 + 1
        .endm

addr1   .macro
        clc
        lda r0
        adc r1
        sta r0
        lda r0 + 1
        adc r1 + 1
        sta r0 + 1
        .endm

; A = r0 >> 7
sh7     .macro
        lda r0
        asl a
        lda r0 + 1
        rol a
        .endm

; ------------------------------------------------------------ the points: turned and on the screen
points  ldx #0
ploop   ldy vx,x
t0      #cterm r0
        ldy vz,x
t1      #cterm r1
        #addr1
        #sh7
        sta tx
        ldy vx,x
t2      #cterm r0
        ldy vy,x
t3      #cterm r1
        #addr1
        ldy vz,x
t4      #cterm r1
        #addr1
        #sh7
        sta ty
        ldy vx,x
t5      #cterm r0
        ldy vy,x
t6      #cterm r1
        #addr1
        ldy vz,x
t7      #cterm r1
        #addr1
        #sh7
        eor #$80
        sta pz,x
        lsr a                   ; (z >> 1) + 64
        clc
        adc far
        tay
        lda persp,y
        sta tr
        tay
        lda tx
        bmi pleft
        jsr umul                ; x * r >> 7
        asl prod
        lda prod + 1
        rol a
        clc
        adc #COLS
        sta pxlo,x
        lda #0
        rol a
        sta pxhi,x
        jmp prow
pleft   jsr neg
        jsr umul
        asl prod
        lda prod + 1
        rol a
        sta t
        lda #COLS
        sec
        sbc t
        sta pxlo,x
        lda #0
        sta pxhi,x
prow    ldy tr
        lda ty
        bmi pabove
        jsr umul                ; y * r >> 8: a row is two lines
        lda prod + 1
        clc
        adc #64
        jmp +
pabove  jsr neg
        jsr umul
        lda #64
        sec
        sbc prod + 1
+       sta py,x
        inx
        cpx #NVERT
        beq +
        jmp ploop
+       rts

; which faces look away, and the colours of all
facing  ldx #0
floop   lda fcnt,x
        bpl +
        lda fhid - 1,x          ; a decal: as the face under it
        sta fhid,x
        jmp fcol
+       ldy nx,x
n0      #cterm r0
        ldy ny,x
n1      #cterm r1
        #addr1
        ldy nz,x
n2      #cterm r1
        #addr1
        #sh7
        eor #$80
        cmp fthr,x
        lda #0
        rol a
        sta fhid,x
        ldy nx,x
l0      #cterm r0
        ldy ny,x
l1      #cterm r1
        #addr1
        ldy nz,x
l2      #cterm r1
        #addr1
        #sh7
        bpl +
        lda #0
+       lsr a
        lsr a
        lsr a
        clc
        adc #AMBIENT
        cmp #16
        bcc +
        lda #15
+       sta lev
fcol    lda lev
        ora fmat,x
        sta fpat,x
        inx
        cpx #NFACE
        beq +
        jmp floop
+       rts

; the parts from the farthest to the nearest (equal ones in their order)
sort    ldx #0
sloop   ldy pmid,x
        lda pz,y
        sta key
        txa
        tay                     ; its place so far
-       beq +
        lda okey - 1,y
        cmp key
        bcs +
        sta okey,y
        lda oidx - 1,y
        sta oidx,y
        dey
        jmp -
+       lda key
        sta okey,y
        txa
        sta oidx,y
        inx
        cpx #NPART
        bne sloop
        rts

        .include "../lib/math.asm"
        .cerror * > $1000, "the low code runs into the buffer by ", * - $1000
low_end

; ------------------------------------------------------------ what goes to $d000
        * = $1000
high_load
        .logical $d000
        .include "victory_sq.inc"
        .include "victory_model.inc"
        .cerror * > $e000, "the tables do not fit under the I/O"
        .fill $e000 - *, 0

; the stores of a span, for each buffer; behind them the addresses of the bytes' stores
NCHAIN  = 189
chaina  .for b = 0, b < NCHAIN, b += 1
        sta BUFA * 256 + b * 128,y
        .next
        rts
c3lo    .byte <(range(NCHAIN + 1) * 3)
        .cerror * > chaina + $300, "the chain is too long"
        .fill chaina + $300 - *, 0
chainb  .for b = 0, b < NCHAIN, b += 1
        sta BUFB * 256 + b * 128,y
        .next
        rts
c3hi    .byte >(chaina + range(NCHAIN + 1) * 3)
        .align 256
hinib   .for i = 0, i < 256, i += 1
        .byte i >> 4
        .next
        .include "victory_tab.inc"
        .include "victory_misc.inc"

; ------------------------------------------------------------ the display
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
a       #delay (\1) / 3
b       #delay (\1) / 3
c       #delay (\1) - 2 * ((\1) / 3)
        .endm

; one raster line: 8 cycles a pixel, 7 before every eighth. Y = the row
line    .for b = 0, b < COLS, b += 1
        .if b & 3
        ldx BUFB * 256 + b * 128,y      ; 4     (high byte: flip)
        .else
        ldx zbuf + b / 4        ; 3
        .fi
        stx $d020               ; 4     left pixel
        lda hinib,x             ; 4
        sta $d020               ; 4     right pixel
        .next
        .cerror * - line != 48 * 47, "the code of a line changed its size"
        ldx #0                  ; 2
        stx $d020               ; 4
        inc kl                  ; 5
        lda kl                  ; 3
        cmp kend                ; 3
        bne +                   ; 3
        jmp kdone
        .cerror (>*) != >(* - 3), "a branch in the line crosses a page"
+       lsr a                   ; 2
        tay                     ; 2
lcopy   .for b = 0, b < COLS, b += 4
        lda BUFB * 256 + b * 128,y      ; 4     (high byte: flip)
        sta zbuf + b / 4        ; 3
        .next
LREST   = LINECYC - 48 * 63 - 24 - 48 * 7 - 3
lk4     #delay LREST
        jmp line                ; 3

kdone   lda ready               ; a new picture: from the next video frame on
        beq kout
        lda #0
        sta ready
        lda shown
        eor #1
        sta shown
        tax
        lda bufs,x
        sta hb
        lda #<line
        sta lp
        lda #>line
        sta lp + 1
        lda #<lcopy
        sta cp_
        lda #>lcopy
        sta cp_ + 1
        ldx #48                 ; eight pixels: four bytes, two pages
-       lda hb
        ldy #2
        sta (cp_),y
        ldy #11 + 2
        sta (lp),y
        clc
        adc #1
        ldy #11 + 12 + 2
        sta (lp),y
        ldy #11 + 24 + 2
        sta (lp),y
        adc #1
        sta hb
        lda cp_
        adc #5
        sta cp_
        bcc +
        inc cp_ + 1
        clc
+       lda lp
        adc #47
        sta lp
        bcc +
        inc lp + 1
+       dex
        bne -
kout    inc vbl
        bne +
        inc vbl + 1
+       lda #1
        sta $d019
        pla
        sta $01
        pla
        tay
        pla
        tax
        pla
rtionly rti

        .align 256
irq     pha
        txa
        pha
        tya
        pha
        lda $01                 ; the program has RAM where the I/O is
        pha
        lda #$35
        sta $01
        lda kfirst
        sta kl
        ; lock to the raster to the cycle (hires.asm)
ktop    ldy #PALTOP - 5
-       lda $d011
        bmi -
        cpy $d012
        bne -
        iny
-       cpy $d012
        bne -
lk1     #longdelay LINECYC - 12         ; (lk*: machine adds to the waits for NTSC)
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
+       #longdelay LINECYC + X0WAIT - (48 * 7 + LREST + 3) - 10
        lda kfirst              ; 3
        lsr a                   ; 2
        tay                     ; 2
        jmp lcopy               ; 3

; NTSC: fewer rows, longer lines
ntsc_on
        lda #2 * NROW0
        sta kfirst
        lda #2 * NROW1
        sta kend
        .for at in (lk1.a, lk1.b, lk1.c, lk2.a, lk2.b, lk2.c, lk3.a, lk3.b, lk3.c)
        lda at + 1
        clc
        adc #126 / 3 / 7
        sta at + 1
        .next
        lda lk4 + 1
        clc
        adc #126 / 7
        sta lk4 + 1
        rts

.if !TEST
; the low byte of the raster's last line, 311 or 262 -> t
lastline
-       lda $d011
        bpl -
-       lda $d012
        ldx $d011               ; (the line counts only if it was not the next frame's first one already)
        bpl +
        sta t
        bmi -
+       rts

; PAL or NTSC, the turbo, the interrupt
machine
        jsr lastline
        lda #0
        sta kfirst
        lda #0                  ; (256: 128 rows of two lines)
        sta kend
        ldx #PALTOP
        lda t
        cmp #30
        bcs +
        jsr ntsc_on
        ldx #NTSCTOP
+       txa
        sec
        sbc #5
        sta ktop + 1
        sbc #2
        sta $d012
        lda #$8f                ; 64 MHz; it comes some seconds after a program starts
        sta $d031
        lda #1
        sta $d030
mwait   lda #0                  ; loops in 50 raster lines: about 580 at 64 MHz
        sta speed
        sta speed + 1
        lda #100
-       cmp $d012
        bne -
-       ldx #64
-       dex
        bne -
        inc speed
        bne +
        inc speed + 1
+       lda $d012
        cmp #150
        bcc --
        lda speed + 1
        cmp #2
        bcc mwait
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #<rtionly
        sta $fffa
        lda #>rtionly
        sta $fffb
        lda #1
        sta $d019
        sta $d01a
        rts
.fi

; ------------------------------------------------------------ the start ($01 = $34)
init    lda #BUFA               ; both buffers black
        sta p + 1
        lda #0
        sta p
        tay
        ldx #COLS
-       sta (p),y
        iny
        bne -
        inc p + 1
        dex
        bne -
        ldx #0
-       lda #255                ; nothing in them
        sta ext,x
        sta ext + $100,x
        lda #0
        sta ext + $80,x
        sta ext + $180,x
        inx
        bpl -
        lda #0
        sta back
        sta ready
        sta vbl
        sta vbl + 1
        sta pics
        sta pics + 1
        sta oldlo
        sta oldlo + 1
        sta oldhi
        sta oldhi + 1
        ldx #1                  ; the second buffer is shown, as the display's code has it
        stx shown
        jmp setback

; ------------------------------------------------------------ the buffer: the last picture goes
clear   ldy #127
        lda #0
        sta cur
-       lda (xmin),y
        cmp (xmax),y
        bcs +
        sta c
        lda (xmax),y
        sta d
        jsr span
        lda #255
        sta (xmin),y
        lda #0
        sta (xmax),y
+       dey
        bpl -
        rts

; the whole bytes c .. d - 1 (c < d) of row Y in the colour cur
span    clc
        ldx d
        lda c3lo,x
        sta q
        lda c3hi,x
        adc boff
        sta q + 1
        ldx c
        lda c3lo,x
        sta spgo + 1
        lda c3hi,x
        adc boff
        sta spgo + 2
        ldx #0
        lda #$60                ; rts
        sta (q,x)
        lda cur
spgo    jsr chaina
        lda #$99                ; sta abs,y
        sta (q,x)
        rts

; the stars: the buffer's old ones go, the new ones come
stars   ldx back
        ldy oldlo,x
        lda oldhi,x
        tax
        lda #0
        jsr starset
        ldx back
        lda tick
        sta oldlo,x
        tay
        lda tick + 1
        sta oldhi,x
        tax
        lda #$ff
; all stars as at the tick X / Y, their colours and-ed with A
starset sta want
        sty soff + 1            ; by speed: tick >> 1, tick, 3 * tick >> 1
        sty r0
        stx r0 + 1
        txa
        lsr a
        tya
        ror a
        sta soff
        tya
        asl a
        sta r1
        txa
        rol a
        tax
        clc
        lda r1
        adc r0
        sta r1
        txa
        adc r0 + 1
        lsr a
        lda r1
        ror a
        sta soff + 2
        ldx #0
-       ldy starv,x
        lda starx,x
        sec
        sbc soff,y
        cmp #COLS
        bcs +
        lsr a
        tay
        lda #0
        ror a
        sta p
        tya
        adc bufhi               ; (the ror left the carry clear)
        sta p + 1
        ldy stary,x
        lda starc,x
        and want
        sta (p),y
+       inx
        cpx #NSTAR
        bne -
        rts

; ------------------------------------------------------------ the craft
ship    lda #1                  ; the parts on faces that look away, the hull, the other parts
        jsr parts
        ldx #0
        lda #HULLEND
        jsr faces
        lda #0
parts   sta want
        ldx #0
-       stx oi
        ldy oidx,x
        ldx pon,y
        lda fhid,x
        cmp want
        bne +
        ldx pfirst,y
        lda pend,y
        jsr faces
+       ldx oi
        inx
        cpx #NPART
        bne -
        rts

; the faces X .. A - 1 that can be seen
faces   sta rend
        stx fi
-       lda fhid,x
        bne +
        jsr poly
+       inc fi
        ldx fi
        cpx rend
        bne -
        rts

; face X
poly    lda fid0,x
        sta pv
        lda fid1,x
        sta pv + 1
        lda fid2,x
        sta pv + 2
        lda fid3,x
        sta pv + 3
        lda fid4,x
        sta pv + 4
        lda fid5,x
        sta pv + 5
        ldy fpat,x
        lda pateven,y
        sta pate
        eor patodd,y
        sta patx
        lda fcnt,x
        and #7
        tax
        lda pv                  ; the first point again, behind the last
        sta pv,x
        lda #255
        sta ymin
        lda #0
        sta ymax
        dex
eloop   stx e
        lda pv,x
        ldy pv + 1,x
        tax
        lda py,x                ; downwards: the right side (the points go clockwise)
        cmp py,y
        bne +
        jmp enext
+       lda #0
        bcc +
        stx t                   ; upwards: the left side, from its other end
        tya
        tax
        ldy t
        lda #1
+       sta side
        lda py,x
        sta ey0
        cmp ymin
        bcs +
        sta ymin
+       lda py,y
        sta ey1
        cmp ymax
        bcc +
        sta ymax
+       lda pxhi,x              ; bytes 8.8 and half a pixel
        lsr a
        lda pxlo,x
        ror a
        sta xa + 1
        lda #0
        ror a
        ora #64
        sta xa
        sec
        lda pxlo,y
        sbc pxlo,x
        sta dx
        lda pxhi,y
        sbc pxhi,x
        sta dneg
        bpl +
        lda #0
        sec
        sbc dx
        sta dx
        lda #0
        sbc dneg
+       sta dx + 1
        lda #0
        sta sl
        sta sl + 1
        lda dx
        ora dx + 1
        beq ewalk               ; straight down
        lda ey1
        sec
        sbc ey0
        tay
        lda reciplo,y
        sta rl
        lda reciphi,y
        sta rh
        ldy rl                  ; |dx| * 32768 / dy, rounded
        lda dx
        jsr umul
        lda prod
        asl a
        lda prod + 1
        adc #0
        sta sl
        ldy rh
        beq +
        lda dx
        jsr umul
        clc
        lda sl
        adc prod
        sta sl
        lda prod + 1
        adc #0
        sta sl + 1
+       lda dx + 1
        beq +
        clc
        lda sl
        adc rl
        sta sl
        lda sl + 1
        adc rh
        sta sl + 1
+       bit dneg
        bpl ewalk
        sec
        lda #0
        sbc sl
        sta sl
        lda #0
        sbc sl + 1
        sta sl + 1
ewalk   ldy ey0
        lda side
        beq eright
-       lda xa + 1
        sta lhi,y
        lda xa
        sta llo,y
        clc
        adc sl
        sta xa
        lda xa + 1
        adc sl + 1
        sta xa + 1
        iny
        cpy ey1
        bne -
        beq enext
eright
-       lda xa + 1
        sta rhi,y
        lda xa
        sta rlo,y
        clc
        adc sl
        sta xa
        lda xa + 1
        adc sl + 1
        sta xa + 1
        iny
        cpy ey1
        bne -
enext   ldx e
        dex
        bmi fill
        jmp eloop

; the rows ymin .. ymax - 1
fill    ldy ymin
        cpy ymax
        bcc +
        rts
+       tya
        lsr a
        lda pate
        bcc +
        eor patx
+       sta cur
frow    lda lhi,y
        sta c
        cmp rhi,y
        bcc fgo
        bne fskip
        lda llo,y               ; the same byte: its left pixel, if that is in and the right one is not
        bmi fskip
        lda rlo,y
        bmi fgo
fskip   jmp fnext
fgo     lda c                   ; what the buffer holds in this row
        cmp (xmin),y
        bcs +
        sta (xmin),y
+       lda rlo,y
        asl a
        lda rhi,y
        sta d
        adc #0
        cmp (xmax),y
        bcc +
        sta (xmax),y
+       lda llo,y
        bpl +
        lda c                   ; the right pixel of the first byte
        lsr a
        tax
        lda #0
        ror a
        sta p
        txa
        adc bufhi
        sta p + 1
        lda cur
        eor (p),y
        and #$f0
        eor (p),y
        sta (p),y
        inc c
+       lda rlo,y
        bpl +
        lda d                   ; the left pixel of the last byte
        lsr a
        tax
        lda #0
        ror a
        sta p
        txa
        adc bufhi
        sta p + 1
        lda cur
        eor (p),y
        and #$0f
        eor (p),y
        sta (p),y
+       lda c
        cmp d
        bcs fnext
        jsr span
fnext   lda cur
        eor patx
        sta cur
        iny
        cpy ymax
        beq +
        jmp frow
+       rts

; variables
oldlo   .fill 2, 0              ; the buffers' stars: the tick
oldhi   .fill 2, 0
okey    .fill NPART + 1, 0
oidx    .fill NPART + 1, 0
high_end
py      = high_end              ; (no image: written before they are read)
pz      = py + NVERT
fhid    = pz + NVERT
fpat    = fhid + NFACE
        .cerror fpat + NFACE > $fffa, "too long by ", fpat + NFACE - $fffa
        .fill $10000 - *, 0
        .here
