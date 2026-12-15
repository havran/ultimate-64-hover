; Flat shaded dithered cube, C64 multicolor bitmap, double buffered by VIC bank.
; ref/raster.py is the spec; run_test.py compares the two pixel for pixel.
;
; Build switches (-D name=value):
;   TEST=1     no VIC setup and no raster wait (py65 harness)
;   PRECALC=1  stage A: geometry comes from a table computed by the reference
;   STOPAT=n   freeze after showing frame n (VICE screenshot check)
;   FREERUN=1  start without waiting for the display (SPACE toggles)
;   SHOWFPS=0|1 frames per second counter in the corner (default on, off with TEST)
;   TURBO=v    value for the Ultimate speed register $d031, 0 = leave it alone
;
; TURBO: bits 0-3 speed index (15 = fastest: 48 MHz on U64, 64 MHz on Elite-II),
; bit 7 = no badline timing. The register only works when "Turbo Control" on the
; machine is "U64 Turbo Registers" or "TurboEnable Bit" (run_ultimate.ps1 sets it).

        .weak
TEST    = 0
PRECALC = 0
STOPAT  = -1
TURBO   = $8f
BOOT    = 0
FLY     = 0             ; the lander's flight (lib/fps.asm, lib/video.asm)
PICFRAMES  = 1             ; video frames per picture
        .endweak

COLOR   = 0             ; one grey ramp for the whole screen
        .include "lib/zp.asm"
        .include "lib/init.asm"
.if PRECALC
        lda #<frames
        sta fp
        lda #>frames
        sta fp+1
.else
        lda #START_A
        sta ang
        lda #START_B
        sta ang+1
        lda #START_C
        sta ang+2
.fi

main_loop
.if !TEST
        lda #2                  ; timing bar: red while rendering
        sta $d020
.fi
        jsr get_frame
        jsr clear_back
        jsr draw_scene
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
        jsr advance
        jmp main_loop

        .include "lib/video.asm"
; ------------------------------------------------------------ geometry
.if PRECALC

get_frame
        ldy #21
-       lda (fp),y
        sta sx,y
        dey
        bpl -
        rts

advance
        lda fp
        clc
        adc #22
        sta fp
        bcc +
        inc fp+1
+       inc framecnt
        lda framecnt
        cmp #NFRAMES
        bne +
        lda #0
        sta framecnt
        lda #<frames
        sta fp
        lda #>frames
        sta fp+1
+       rts

.else

advance
        inc framecnt
        lda ang
        clc
        adc #STEP_A
        sta ang
        lda ang+1
        clc
        adc #STEP_B
        sta ang+1
        lda ang+2
        clc
        adc #STEP_C
        sta ang+2
        rts

get_frame
        jsr build_matrix
        jsr xform_vertices
        jmp light_faces

        .include "lib/matrix.asm"
xform_vertices
        lda #3
        sta dstep               ; walk matrix rows
        lda #7
        sta vidx
vloop   ldx vidx
        lda cube_vx,x
        sta vec
        lda cube_vy,x
        sta vec+1
        lda cube_vz,x
        sta vec+2
        ldx #2
        jsr dot3                ; z
        tay
        lda reciptab,y
        sta recipv
        ldx #0
        jsr dot3                ; x
        jsr project
        clc
        adc #SCR_CX
        ldx vidx
        sta sx,x
        ldx #1
        jsr dot3                ; y
        jsr project
        clc
        adc #SCR_CY
        ldx vidx
        sta sy,x
        dec vidx
        bpl vloop
        rts

; A = signed coordinate -> A = sign(A) * ((|A| * recipv) >> 8)
project sta tmp
        cmp #0
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy recipv
        jsr umul
        lda prod+1
        bit tmp
        bpl +
        eor #$ff
        clc
        adc #1
+       rts

light_faces
        lda #1
        sta dstep               ; walk matrix columns
        lda #LIGHT_X
        sta vec
        lda #LIGHT_Y
        sta vec+1
        lda #LIGHT_Z
        sta vec+2
        ldx #0
        jsr dot3
        sta mat+9
        ldx #3
        jsr dot3
        sta mat+10
        ldx #6
        jsr dot3
        sta mat+11
        lda #5
        sta fidx
floop   ldx fidx
        ldy face_v0,x
        lda sx,y
        sta x0
        lda sy,y
        sta y0
        ldy face_v1,x
        lda sx,y
        sec
        sbc x0
        sta ddx1
        lda sy,y
        sec
        sbc y0
        sta ddy1
        ldy face_v2,x
        lda sx,y
        sec
        sbc x0
        sta ddx2
        lda sy,y
        sec
        sbc y0
        sta ddy2
        lda ddx1
        ldy ddy2
        jsr smul
        jsr acc_load
        lda ddy1
        ldy ddx2
        jsr smul
        lda acc
        sec
        sbc prod
        sta acc
        lda acc+1
        sbc prod+1
        bmi hidden              ; cross <= 0: back face
        ora acc
        beq hidden
        ldx fidx
        lda face_nx,x
        sta vec
        lda face_ny,x
        sta vec+1
        lda face_nz,x
        sta vec+2
        ldx #9
        jsr dot3                ; normal . light
        tay
        lda shadetab,y
        bne store               ; always: levels are >= 2
hidden  lda #0
store   ldx fidx
        sta flevel,x
        dec fidx
        bpl floop
        rts

        .include "lib/math.asm"
.fi

; ------------------------------------------------------------ rasterizer
draw_scene
        lda #0
        sta fidx
dsloop  ldx fidx
        lda flevel,x
        beq dsnext
        sta level
        ldy face_v0,x
        lda sx,y
        sta px
        lda sy,y
        sta py
        ldy face_v1,x
        lda sx,y
        sta px+1
        lda sy,y
        sta py+1
        ldy face_v2,x
        lda sx,y
        sta px+2
        lda sy,y
        sta py+2
        ldy face_v3,x
        lda sx,y
        sta px+3
        lda sy,y
        sta py+3
        jsr draw_poly
dsnext  inc fidx
        lda fidx
        cmp #6
        bne dsloop
        rts

; quad px/py, shade level
draw_poly
        lda py
        sta ymin
        sta ymax
        ldx #3
-       lda py,x
        cmp ymin
        bcs +
        sta ymin
+       cmp ymax
        bcc +
        sta ymax
+       dex
        bne -
        lda ymin
        cmp ymax
        bne +
        rts
+       tax
-       lda #255
        sta left,x
        lda #0
        sta right,x
        inx
        cpx ymax
        bne -

edgecall .macro
        lda px+\1
        sta x0
        lda py+\1
        sta y0
        lda px+\2
        sta x1
        lda py+\2
        sta y1
        jsr edge
        .endm

        #edgecall 0, 1
        #edgecall 1, 2
        #edgecall 2, 3
        #edgecall 3, 0
        jmp fill

; walk one edge (x0,y0)-(x1,y1), widening left/right
edge    lda y0
        cmp y1
        beq edone
        bcc esorted
        ldx y1
        sta y1
        stx y0
        lda x0
        ldx x1
        sta x1
        stx x0
esorted lda y1
        sec
        sbc y0
        sta edy
        ldx #0
        lda x1
        sec
        sbc x0
        bcs +
        eor #$ff
        adc #1                  ; carry is clear here
        ldx #1
+       sta quo+1               ; dividend |dx| * 256
        stx dsign
        lda #0
        sta quo
        ldx #16                 ; A = remainder
-       asl quo
        rol quo+1
        rol a
        cmp edy
        bcc +
        sbc edy
        inc quo
+       dex
        bne -
        lda dsign
        beq +
        sec
        lda #0
        sbc quo
        sta quo
        lda #0
        sbc quo+1
        sta quo+1
+       lda x0
        sta xacc+1
        lda #$80
        sta xacc
        ldy y0
walk    lda xacc+1
        cmp left,y
        bcs +
        sta left,y
+       cmp right,y
        bcc +
        sta right,y
+       lda xacc
        clc
        adc quo
        sta xacc
        lda xacc+1
        adc quo+1
        sta xacc+1
        iny
        cpy y1
        bne walk
edone   rts

        .include "lib/fill.asm"
        .include "lib/fps.asm"
        .include "data.inc"

        .cerror * > $4000, "code and data overlap the screen at $4000"
