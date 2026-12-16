; Step C: several flat shaded ships with 16 bit screen coordinates, clipping and
; painter's ordering. ref/scene.py is the spec; run_ship_test.py compares the two
; pixel for pixel.
;
; Build switches (-D name=value):
;   NOBJ=1..8  number of ships
;   COLOR=0|1  a colour ramp per ship (screen RAM, double buffered); default 1
;   VIEWER=1   model viewer: F1 changes the model, + and - the number of ships
;              (viewer.asm)
;   MODEL=n    viewer: model shown at start
;   STARTN=1..8  viewer: ships at start
;   TEST=1     no VIC setup and no raster wait (py65 harness)
;   STOPAT=n   freeze after showing frame n (VICE screenshot check)
;   SHOWFPS=0|1 counter in the corner (default on, off with TEST)
;   FREERUN=1  start without waiting for the display (SPACE toggles)
;   TURBO=v    value for the Ultimate speed register $d031, 0 = leave it alone

        .weak
TEST    = 0
STOPAT  = -1
TURBO   = $8f
FLY     = 0             ; the lander's flight (lib/fps.asm, lib/video.asm)
OCCLUDE = 0             ; the lander's craft hiding (poly16.asm)
PICFRAMES  = 1             ; video frames per picture
NOBJ    = 3
BOOT    = 0
COLOR   = 1
VIEWER  = 0
MODEL   = 0
STARTN  = 1
        .endweak

        .include "lib/zp.asm"
        .include "lib/init.asm"
        jsr qtab_init           ; slopes of short edges
.if VIEWER
        jsr viewer_init
.fi

main_loop
.if !TEST
        lda #2                  ; timing bar: red while rendering
        sta $d020
.fi
.if COLOR
        jsr clear_dirty
.else
        jsr clear_back
.fi
        jsr draw_scene
.if VIEWER
        jsr draw_name
.fi
.if COUNTER
        jsr fps_draw
.fi
.if !TEST
        lda #0
        sta $d020
        jsr wait_flip
.if COUNTER
        jsr frame_shown
.fi
.fi
.if VIEWER
        jsr model_keys
.fi
frame_done
.if STOPAT >= 0
        lda framecnt
        cmp #STOPAT
        bne +
halt    jmp halt
+
.fi
        lda backhi
        eor #$80                ; $60 <-> $e0
        sta backhi
        inc framecnt
        jmp main_loop

        .include "lib/video.asm"
        .include "lib/matrix.asm"
        .include "lib/math.asm"

        .include "scene.asm"
        .include "poly16.asm"
.if VIEWER
        .include "viewer.asm"
        .cerror !TEST && !COUNTER, "F1 is sampled by the video frame counter"
.fi
        .include "lib/fill.asm"
        .include "lib/fps.asm"

ncells  .byte 0, 0              ; entries in the clear lists
rowmin  .fill 25
rowmax  .fill 25
objzlo  .fill MAXOBJ
objzhi  .fill MAXOBJ
order   .fill MAXOBJ
facelvl .fill NFACE, 0
vused   .fill NVERT, 0
scrxlo  .fill NVERT
scrxhi  .fill NVERT
scrylo  .fill NVERT
scryhi  .fill NVERT

        .include "ship.inc"

        .cerror * > $4000, "code and data overlap the screen at $4000"

.if VIEWER
        * = $4400               ; free RAM: VIC bank 1 only shows screen and bitmap
        .include "models.inc"
        .cerror * > $6000, "model records overlap the bitmap at $6000"
.fi
