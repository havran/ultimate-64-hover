; Prototype: the 3D ship scene of ship.asm in 16 colours, shown by racing the beam (see proto.asm).
; 160 x 76 pixels: 19 character rows, one left out above the picture and five below it. A raster
; interrupt writes the front buffer to the border colour for 152 lines; the rest of every frame the
; main loop renders into the back buffer. Needs the Ultimate's turbo at 64 MHz.
;
; The scene, the transform and the polygon walker are ship.asm's (scene.asm, poly16.asm); only the
; span fill and the screen are new. Spec: mega/ref_ships.py, check: mega/test_ships.py.
;
; Build:  python mega/gen_mega.py
;         64tass -a -q mega/ships.asm -o mega/ships.prg -l mega/ships.lbl      (-D TEST=1: harness)

        .weak
TEST    = 0
NOBJ    = 5             ; 8 also fit one PAL frame, barely (py65)
STOPAT  = -1
        .endweak

VIEWER  = 0
COLOR   = 0             ; no screen RAM colours: every pixel has its own
FLY     = 0
OCCLUDE = 0
BOOT    = 0
SHOWFPS = 0
TURBO   = $8f

TOPLINE = 59            ; raster line of the picture's first line (normal screen top + 8)
LINECYC = 3969          ; CPU cycles of a raster line (63 * 63)
X0WAIT  = 1048          ; cycles from seeing line TOPLINE to the first pixel pair
LINEWAIT = LINECYC - 2565 ; what a line of 160 pixels and its bookkeeping leave
BUF_A   = $40           ; high bytes of the two buffers: 76 rows, 128 bytes apart, 80 used
BUF_B   = $a0

klcnt   = $e0           ; the interrupt's line 0 .. LINES - 1
kptr    = $e1           ; 2 bytes: the row it shows
kfront  = $e3           ; the buffer it shows in this frame
front   = $e4           ; the buffer to show from the next frame on
barcol  = $e6           ; 0: nothing; a colour: the border around the picture has it while rendering
barnow  = $e7

        .include "../lib/zp.asm"
        .include "../lib/init.asm"
        LINES = SCRBOT * 2
        jsr qtab_init           ; slopes of short edges
        lda #BUF_B              ; draw into B while A (empty) is shown
        sta backhi
        lda #BUF_A
        sta front
        lda #0
        sta barcol
        sta barnow
        sta nosync
        sta vbl
        lda #BUF_A
        sta kfront
.if !TEST
        cli
.fi

main_loop
.if !TEST
        lda barcol
        sta barnow
        sta $d020
.fi
        jsr clear_back
        jsr draw_scene
.if !TEST
        lda #0
        sta barnow
        sta $d020
.fi
.if !TEST
        lda nosync              ; 1: do not wait, count how fast it renders
        bne publish
-       lda front               ; the picture before this one must have been on the screen
        cmp kfront
        bne -
publish
.fi
        lda backhi              ; the next frame the interrupt draws is this one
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
        jsr clear_a
        jsr clear_b
        lda #<irq
        sta $fffe
        lda #>irq
        sta $ffff
        lda #TOPLINE - 2
        sta $d012
        lda #1
        sta $d01a
        sta $d019
        rts
.fi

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

irq     pha
        txa
        pha
        tya
        pha
        inc vbl
        lda front
        sta kfront
        sta kptr + 1            ; row 0
        lda #0
        sta klcnt
        sta kptr
        ldy #0
        ldx #TOPLINE
-       cpx $d012
        bne -
        #delay X0WAIT
        jmp line

        .align 256
; one line of 160 pixels = 80 bytes. A pixel is 16 cycles, every fourth one 15.
line
        .for k = 0, k < 80, k += 1
        lda (kptr),y            ; 5
        sta $d020               ; 4     the left pixel: the VIC takes the low nibble
        tax                     ; 2
        lda hinib,x             ; 4
        .fill 3, $ea            ; 6
        sta $d020               ; 4     the right pixel, 16 cycles after the left one
        iny                     ; 2
        .if k == 79
        .fill 2, $ea            ; 7     black 15 cycles after the last pixel
        bit $00
        .elsif k & 1
        .fill 2, $ea            ; 4     15 to the next pixel
        .else
        nop                     ; 5     16
        bit $00
        .fi
        .next
        lda #0                  ; 2
        sta $d020               ; 4
        inc klcnt               ; 5
        ldx klcnt               ; 3
        cpx #LINES              ; 2
        beq kdone               ; 2
        lda ptrlo,x             ; 4
        sta kptr                ; 3
        lda ptrhi,x             ; 4
        clc                     ; 2
        adc kfront              ; 3
        sta kptr + 1            ; 3
        ldy #0                  ; 2
        #delay LINEWAIT
        jmp line                ; 3
kdone   lda #1                  ; acknowledged only now: if this interrupt began late, its wait for
        sta $d019               ; line TOPLINE has passed the raster compare again, and it would
        lda barnow              ; start over at once, for ever, without a cycle for the rendering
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
ptrlo   .for i = 0, i < LINES, i += 1
        .byte ((i >> 1) & 1) << 7
        .next
        .align 256
ptrhi   .for i = 0, i < LINES, i += 1
        .byte i >> 2
        .next

; ------------------------------------------------------------ clear the back buffer
clearbuf .macro
        lda #0
        ldx #79
again
        .for row = 0, row < SCRBOT, row += 1
        sta \1 * 256 + row * 128,x
        .next
        dex
        bmi +
        jmp again
+       rts
        .endm

clear_back
        bit backhi
        bpl clear_a
        jmp clear_b
clear_a #clearbuf BUF_A
clear_b #clearbuf BUF_B

; ------------------------------------------------------------ span fill
; rows ymin .. ymax - 1, pixels left .. right - 1, two pixels a byte. The colours: the table of the
; ship (obj) or of the details (a face with a parent), and level; a checkerboard of two.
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
        bcs fnext
        lda rlo,x
        sta p0
        lda rhi,x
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
        sbc first               ; whole bytes
        beq fnext
        tay
        lda centry,y
        sta cjsr + 1            ; the high byte never changes
        ldy first
        lda pat
cjsr    jsr chain
fnext   inx
        cpx ymax
        bne frow
        rts

        .align 256
chain
        .for i = 0, i < 80, i += 1
        sta (p0),y
        iny
        .next
chain_end
        rts
        .cerror chain_end - chain != 240, "chain entry size changed"

centry  .byte <(240 - 3 * range(81))
left    .fill 101
right   .fill 101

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

        .include "mega.inc"

        .cerror * > BUF_A * 256, "code and data overlap buffer A"
