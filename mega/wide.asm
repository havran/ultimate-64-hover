; The 3D ship scene in 320 x 152 hires pixels, 16 colours, with one buffer, 25 pictures a second.
;
; The picture is shown by racing the beam (hires.asm) from a raster interrupt; rendering happens only
; outside it, so one buffer is enough if clearing and filling fit between two displays:
;   phase 1  transform and walk the edges; every row of a polygon is appended to its row's list of
;            spans (bytes 160..255 of the row's page, which are never shown). No pixel is touched.
;   phase 2  right after a display: row by row, clear what the last picture had and fill the spans.
; A picture stays for at least `hold` video frames ($16).
;
; Spec: mega/ref_wide.py, check: mega/test_wide.py.
;
; Build:  python mega/gen_wide.py
;         64tass -a -q mega/wide.asm -o mega/wide.prg -l mega/wide.lbl   (-D TEST=1: harness)
;
; Memory: code and tables $0801-$37ff, the buffer $3800-$cfff (152 rows of 256 bytes), row counts
; $0200, left/right $0400-$07ff, slope table $e000, tables $f000-$f9ff, patterns and extents $fa00-$ff97.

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
XBIG    = 1
SCRW    = 320           ; x of the spans: 0 .. 320, the right end excluded
SCRBOT  = 152           ; rows
QTAB    = $e000

LINES   = SCRBOT
TOPLINE = 59            ; raster line of the picture's first line
LINECYC = 3969
X0WAIT  = 1036          ; as hires.asm
LINEWAIT = 502
BUF     = $38           ; high byte of the buffer

klcnt   = $10           ; the interrupt's line
barcol  = $13           ; timing bar: the border around the picture while phase 1 runs (0: black)
barcol2 = $22           ; and while phase 2 clears and fills
barnow  = $14
black   = $15
hold    = $16
lastvbl = $17           ; video frame in which the last picture was drawn
phase   = $18           ; 0 .. 15: the picture this many cycles earlier
kvec    = $19           ; 2 bytes
npoly   = $1b
pnum    = $23
pflags  = $1c           ; a span: polygon number, bit 6 odd left end, bit 7 odd right end
firstb  = $1d           ; its first byte
lastb   = $1e           ; the byte after its last whole one
next    = $1f           ; offset of the next record in the row's list
rowend  = $20
fillrow    = $21
zbuf    = $d8           ; 40 bytes: the zero page bytes of the line's row ($d8 .. $ff)

cnt     = $0200         ; per row: where the next span goes (160 .. 253, 0: the list is full)
left    = $0400         ; per row of the polygon being walked, 16 bit: high bytes a page higher
right   = $0600
ppat0   = $fa00         ; pattern of a span by its flags byte, even rows; odd rows a page higher
oldmin  = $fc00         ; per row: the bytes the picture in the buffer uses
oldmax  = $fd00

; work arrays in the free page below the edge tables
objzlo  = $0300
objzhi  = objzlo + MAXOBJ
order   = objzhi + MAXOBJ
facelvl = order + MAXOBJ
vused   = facelvl + NFACE
scrxlo  = vused + NVERT
scrxhi  = scrxlo + NVERT
scrylo  = scrxhi + NVERT
scryhi  = scrylo + NVERT
        .cerror scryhi + NVERT > $0400, "the work arrays do not fit their page"

        .include "../lib/zp.asm"
        .include "../lib/init.asm"
        jsr copy_high
        jsr qtab_init
        jsr clear_all
        ldx #0
        txa
-       sta $0300,x
        inx
        bne -
        ldx #0
-       lda #255
        sta oldmin,x
        lda #0
        sta oldmax,x
        inx
        bne -
        sta barcol
        sta barcol2
        sta barnow
        sta black
        sta nosync
        sta vbl
        sta lastvbl
        lda #2
        sta hold
        lda #8
        sta phase
.if !TEST
        cli
.fi

main_loop
.if !TEST
        lda barcol
        sta barnow
        sta $d020
.fi
        jsr reset_rows
        jsr draw_scene          ; phase 1
phase1_done
.if !TEST
        lda #0                  ; waiting is not drawing
        sta barnow
        sta $d020
        lda nosync              ; 1: do not wait, count how fast it renders
        bne publish
wait    lda vbl
-       cmp vbl                 ; a display has just ended ...
        beq -
        lda vbl
        sec
        sbc lastvbl             ; ... and the picture before had its hold video frames
        cmp hold
        bcc wait
publish lda vbl
        sta lastvbl
.fi
phase2
.if !TEST
        lda barcol2
        sta barnow
        sta $d020
.fi
        jsr show_picture
.if !TEST
        lda #0
        sta barnow
        sta $d020
.fi
frame_done
.if STOPAT >= 0
        lda framecnt
        cmp #STOPAT
        bne +
halt    jmp halt
+
.fi
        inc framecnt
        jmp main_loop

rtionly rti

; the tables that live at $f000
copy_high
        ldx #0
-
        .for page = 0, page < 10, page += 1
        lda high_load + page * 256,x
        sta $f000 + page * 256,x
        .next
        inx
        bne -
        rts

; the colour of the polygon being walked -> Y = its place in cpat0 / cpat1
span_colour
        ldx fidx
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
        ldx npoly
        cpx #64
        bcc +
        rts                     ; carry set: no number left (more polygons than the ships have)
+       lda cpat0,y
        sta ppat0,x
        sta ppat0 + $40,x
        sta ppat0 + $80,x
        sta ppat0 + $c0,x
        lda cpat1,y
        sta ppat0 + $100,x
        sta ppat0 + $140,x
        sta ppat0 + $180,x
        sta ppat0 + $1c0,x
        stx pnum
        inc npoly
        clc
        rts

        .include "engine.asm"

        .include "../lib/matrix.asm"
        .include "../lib/math.asm"
        .include "../scene.asm"
        .include "../poly16.asm"

        .include "wide_q.inc"       ; before the page boundary the squares start at
        .include "wide.inc"

high_load                       ; may reach into the buffer: copied before it is cleared
        .cerror * > BUF * 256, "code and tables overlap the buffer"
        .logical $f000
        .include "wide_hi.inc"
        .cerror * != $fa00, "copy_high copies ten pages"
        .here
