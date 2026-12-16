; The landscape with the hovercraft in 320 x 144 hires pixels, 16 colours, 25 pictures a second.
;
; The display and the renderer are engine.asm's (as wide.asm). The world, the camera and the drawing
; order are lander.asm's, the craft is craft.asm's model, drawn as polygons into the same picture:
; no sprites. The craft flies (flight.asm): the joystick in port 2 turns and tilts it, which pushes
; it that way, fire is the engine upwards.
;
; Spec: mega/ref_land.py, check: mega/test_land.py.
;
; Build:  python mega/gen_land.py
;         64tass -a -q mega/land.asm -o mega/land.prg -l mega/land.lbl   (-D TEST=1: harness)
;
; Memory: code and tables $0801-$3fff, the picture $4000-$cfff, under the I/O the world's window $d000, the exhaust $d200 and the polygon filler $d300
; (RAM under the I/O: $01 = $34 while drawing; the world itself is in the REU, which the program
; needs), slope table $e000, multiply and 1/z tables $f000-$faff,
; the last two of those pages are the span patterns, extents $fd00-$ff5f, row counts $0200, more tables $0400-$07ff (the screen is off).

        .weak
TEST    = 0
STOPAT  = -1
        .endweak

TURBO   = $8f
XBIG    = 1             ; poly16.asm: x is 16 bit
SCRW    = 320
SCRBOT  = 144
QTAB    = $e000
OCCLUDE = 0
FLY     = 1             ; flight.asm; craft_math.asm: fire does not mask a direction
ENGFILL = 0             ; engine.asm: its own filler is not used, tri.asm writes the spans
INNER   = 1             ; engine.asm: do not clear what innl .. innr says will be drawn over
BOOT    = 0
SHOWFPS = 0
JOY     = 1
CRAFT   = 1

LINES   = SCRBOT
FBAR    = $02c0         ; the fuel bar's cells (FBARN bytes), for the display interrupt
TOPLINE = 59
LINECYC = 3969
X0WAIT  = 1036
LINEWAIT = 502
BUF     = $40

klcnt   = $10           ; engine.asm, as in wide.asm
barcol  = $13
barnow  = $14
black   = $15
hold    = $16
lastvbl = $17
phase   = $18
kvec    = $19
npoly   = $1b
pnum    = $23
pflags  = $1c
firstb  = $1d
lastb   = $1e
next    = $1f
rowend  = $20
fillrow = $21
barcol2 = $22
zbuf    = $d8

; landscape
camtx   = $a0
camtz   = $a1
fx      = $a2
fz      = $a3
zk      = $a4           ; 2 bytes
recip   = $a6
sxacc   = $a7           ; 3 bytes
xstep   = $aa           ; 2 bytes
hrow    = $ac           ; 2 bytes
mx      = $ae
vi      = $af
ccount  = $b0
krow    = $b1
tcol    = $b2
fl      = $b3
hrow2   = $b4           ; 2 bytes: the next map row
mx1     = $b6
mz      = $b7           ; the tile row's map row, from the pad
hfl     = $b8
tramp   = $b9           ; 16 * the tile's colour ramp
ptmp    = $ba
; joystick camera
camx    = $bb           ; 2 bytes
camz    = $bd           ; 2 bytes
joyinj  = $c2
joyval  = $c3
c_yaw   = $c4
c_tilt  = $c5
c_camh  = $c6
c_srow  = $c7
late    = $c8           ; pictures shown late (for measuring)
c_rb2   = $d6           ; twice how far below the camera the craft is seen from
c_yoff  = $d7           ; lines it stands lower than that alone would put it
padrow  = $bf           ; 2 bytes: the pad flags of the tile row
wptr    = $04           ; 2 bytes (world.asm)
wptr2   = $07           ; 2 bytes
yfull   = $c9           ; rows yfull .. yend - 1: the mesh fills the bytes innl .. innr - 1
yend    = $ca
itop    = $cb
icur    = $cc
ixlo    = $cd
ibot    = $cf
ival    = $d0
imrg    = $d1
imirr   = $d2
iptr    = $d3           ; 2 bytes
ixhi    = $d5
; craft
c_gptr  = $60           ; 2 bytes
c_r0    = $62           ; 2 bytes
c_r1    = $64           ; 2 bytes
c_i     = $66
c_tmp   = $67           ; 2 bytes
c_zmin  = $69
c_cx    = $6a
c_z8    = $6b
c_rc    = $6c
c_gu    = $6d
c_gt    = $6e
c_gix   = $6f
c_giz   = $70
c_gfx   = $71
c_h0    = $72
c_h1    = $73
c_front = $74

cnt     = $0200
ppat0   = $fb00
oldmin  = $fd00
oldmax  = $fd98
innl    = $fe30         ; 152 bytes each
innr    = $fec8

HMAP    = $d000         ; world.asm's HWIN
NCRAFT  = NCORN + 4             ; screen points: the corners, the shadow's, the craft's

        .include "../lib/zp.asm"
        .include "../lib/init.asm"
        jmp start_up            ; the start-up code lies behind the data, in the picture
booted  jsr clear_all           ; from here on the picture's memory is the picture
.if !TEST
        cli
.fi

main_loop
.if !TEST
        lda barcol
        sta barnow
        sta $d020
.fi
        jsr step                ; a picture is two video frames: two ticks of the world
        jsr step
        lda #$34                ; RAM everywhere: the height map is under the I/O
        sta $01
        jsr reset_rows
        jsr draw_land           ; phase 1
        lda #$35
        sta $01
phase1_done
.if !TEST
        lda #0
        sta barnow
        sta $d020
        lda nosync
        bne publish
wait    lda vbl
-       cmp vbl
        beq -
        lda vbl
        sec
        sbc lastvbl
        cmp hold
        bcc wait
        beq publish
        inc late                ; a picture that was not ready in time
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
        jsr radar_draw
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

; y of vertex \1 < y of vertex \2: N set
below   .macro
        lda vyl + \1
        cmp vyl + \2
        lda vyh + \1
        sbc vyh + \2
        .endm

; ------------------------------------------------------------ what needs no clearing
; A point inside the projected outline of the mesh (near edge, sides, far edge) is covered by a
; face that looks at us. So in a row below every far corner and above every near corner everything
; between the two sides gets drawn: right of the rightmost place where the left side edge crosses
; the row and left of the leftmost where the right one does (a hill on a side makes it cross more
; than once). Each piece of a side counts with that one of its two vertices' x which claims less.
; Such rows need clearing only outside of that.

; A = y of corner \1 (register x or y), 0 .. 255
cornery .macro
        lda scryhi,\1
        beq in
        asl a
        lda #0                  ; above the screen
        bcs done
        lda #255                ; far below it
        bne done
in      lda scrylo,\1
done
        .endm

FARROW  = TILESZ * (TILESX + 1)

; innl = the first byte drawn whole, innr = 160 - the byte after the last one
inner_rows
        lda #0
        sta yfull
        ldx #FARROW             ; the lowest far corner
farl    #cornery x
        cmp yfull
        bcc +
        sta yfull
+       inx
        cpx #NCORN
        bne farl
        lda #SCRBOT             ; the highest near corner
        sta yend
        ldx #TILESX
nearl   #cornery x
        cmp yend
        bcs +
        sta yend
+       dex
        bpl nearl
        lda yfull
        cmp yend
        bcc +
        rts                     ; no such row
+       lda #<innl
        sta iptr
        lda #>innl
        sta iptr + 1
        ldx #0
        txa
        jsr side
        lda #<innr
        sta iptr
        lda #>innr
        sta iptr + 1
        ldx #TILESX
        lda #$80

; X = a side's near corner, A = 0: the left side, $80: the right one, its x mirrored (320 - x)
side    sta imirr
        lda yend
        sta icur                ; rows icur .. yend - 1 have a value
sseg    #cornery x
        sta ibot
        txa
        clc
        adc #TILESX + 1
        tay                     ; Y = the farther vertex
        #cornery y
        cmp ibot
        bcc sup                 ; as usual, the farther one is higher up
        pha
        lda ibot
        sta itop
        pla
        sta ibot
        jmp sclip
sup     sta itop
sclip   lda itop                ; rows [itop, ibot) are crossed, of those asked for
        cmp yfull
        bcs +
        lda yfull
        sta itop
+       lda yend
        cmp ibot
        bcs +
        sta ibot
+       lda itop
        cmp ibot
        bcc +
        jmp snext
+       lda scrxlo,y            ; the larger x of the two, on the right side the smaller
        cmp scrxlo,x
        lda scrxhi,y
        sbc scrxhi,x
        eor imirr
        bpl sfar
        lda scrxlo,x
        sta ixlo
        lda scrxhi,x
        jmp shave
sfar    lda scrxlo,y
        sta ixlo
        lda scrxhi,y
shave   bit imirr
        bpl splain
        sta ixhi
        sec
        lda #<SCRW
        sbc ixlo
        sta ixlo
        lda #>SCRW
        sbc ixhi
splain  cmp #0
        bmi szero               ; first whole byte = (x + 1) / 2
        cmp #2
        bcs smax
        lsr a
        lda ixlo
        ror a
        adc #0
        cmp #160
        bcc sval
smax    lda #160
        bne sval
szero   lda #0
sval    sta ival
        ldy itop
        cpy icur
        bcs smrg                ; no new row
        lda icur
        sta imrg
        sty icur
        lda ival
-       sta (iptr),y
        iny
        cpy imrg
        bne -
smrg    cpy ibot                ; rows crossed before: the larger of the two
        bcs snext
        lda (iptr),y
        cmp ival
        bcs +
        lda ival
        sta (iptr),y
+       iny
        bne smrg
snext   txa
        clc
        adc #TILESX + 1
        tax
        cmp #FARROW
        bcs +
        jmp sseg
+       rts

        .include "engine.asm"
        .include "flight.asm"
        .include "world.asm"
        .include "plume.asm"
        .include "../craft_math.asm"

; ------------------------------------------------------------ a picture
cam_cells
        lda camx + 1
        sta camtx
        ldy camx
        lda fract,y
        sta fx
        lda camz + 1
        sta camtz
        ldy camz
        lda fract,y
        sta fz
        rts

draw_land
        jsr cam_cells
        jsr craft_setup

        ; corner (TILESX + 1) * row + column (row 0 nearest), in hires pixels:
        ; x = (CX << 7 - (HALFW + fx) * r + column * TILE * r) >> 7, y = CY + ((camh - h) * r >> 7)
        sec
        lda #<ZNEAR
        sbc fz
        sta zk
        lda #>ZNEAR
        sbc #0
        sta zk + 1
        lda #0
        sta krow
        sta vi
prow    ldx zk                  ; r = 1/z of this row
        lda zk + 1
        clc
        adc #>recipz
        sta rz + 2
rz      lda recipz,x            ; (page patched)
        sta recip
        sta cm1 + 1             ; patch the row's multiply
        sta cm3 + 1
        eor #$ff
        sta cm2 + 1
        sta cm4 + 1
        lda #TILE
        ldy recip
        jsr umul
        lda prod
        sta xstep
        lda prod + 1
        sta xstep + 1
        lda fx
        clc
        adc #HALFW
        ldy recip
        jsr umul
        sec                     ; sxacc = CX << 7 - (HALFW + fx) * r
        lda #<(SCR_CX * 128)
        sbc prod
        sta sxacc
        lda #>(SCR_CX * 128)
        sbc prod + 1
        sta sxacc + 1
        lda #0
        sbc #0
        sta sxacc + 2
        lda camtz
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow + 1
        lda camtx
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta mx
        lda #TILESX + 1
        sta ccount
pcol    ldy mx
        sec
        lda c_camh
        sbc (hrow),y
        tay
        sec
cm1     lda sqlo,y              ; patched: (camh - h) * r
cm2     sbc negsqlo,y
        sta ptmp
cm3     lda sqhi,y
cm4     sbc negsqhi,y
        asl ptmp                ; >> 7: the high byte and the low byte's top bit
        rol a
        tay
        lda #0
        rol a
        tax
        tya
        clc
        adc #SCR_CY
        ldy vi
        sta scrylo,y
        txa
        adc #0
        sta scryhi,y
        lda sxacc               ; x = sxacc >> 7
        asl a
        lda sxacc + 1
        rol a
        sta scrxlo,y
        lda sxacc + 2
        rol a
        sta scrxhi,y
        clc
        lda sxacc
        adc xstep
        sta sxacc
        lda sxacc + 1
        adc xstep + 1
        sta sxacc + 1
        bcc +
        inc sxacc + 2
+       inc vi
        lda mx
        clc
        adc #1
        and #MAPMASK
        sta mx
        dec ccount
        bne pcol
        clc
        lda zk
        adc #TILE
        sta zk
        bcc +
        inc zk + 1
+       inc krow
        lda krow
        cmp #TILESZ + 1
        beq +
        jmp prow
+       jsr inner_rows

; rows from the back to the front; in a row the outer tiles first (colorder)
tiles   lda #TILESZ - 1
        sta krow
trowl   lda camtz
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow + 1
        adc #>(PWIN - HWIN)
        sta padrow + 1
        lda hrow
        sta padrow
        inx
        txa
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow2
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow2 + 1
        ; fog step of this row: 8 * (TILESZ - 1 - krow) + fz >> 2 in the last FOGROWS rows, else 16
        lda #TILESZ - 1
        sec
        sbc krow
        ldx #16
        cmp #FOGROWS
        bcs +
        asl a
        asl a
        asl a
        sta ptmp
        lda fz
        lsr a
        lsr a
        clc
        adc ptmp
        tax
+       lda fogrowlo,x
        sta fogget + 1
        lda fogrowhi,x
        sta fogget + 2
        lda #0
        sta tcol
tcoll   ldx tcol
        lda colorder,x
        tax                     ; X = column
        ldy krow
        clc
        adc rowbase,y
        sta fl
        txa
        clc
        adc camtx
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta mx
        clc
        adc #1
        and #MAPMASK
        sta mx1
        ; the tile's class and level
        ldy mx
        lda (padrow),y
        bpl notpad
        lda #32                 ; pad
        sta tramp
        lda #8
        bne shade
notpad  ldy mx
        lda (hrow),y
        sta hfl
        ora (hrow2),y
        ldy mx1
        ora (hrow),y
        ora (hrow2),y
        bne land
        lda #16                 ; sea
        sta tramp
        lda #2 + SEA_UP
        bne shade
land    lda #0
        sta tramp
        lda (hrow),y            ; front right - front left: rising to the right faces the light
        sec
        sbc hfl
        clc
        adc #32
        tay
        lda hfl
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc div3,y
        clc
        adc #6
        bmi dark
        cmp #3
        bcs +
dark    lda #3
+       cmp #13
        bcc shade
        lda #12
shade   tax
fogget  lda fogtab,x            ; (patched per row) fogged level
        ora tramp
        tax
        lda pidtab,x
        sta tpat
        ; one quad: front left, back left, back right, front right
        ldy fl
        .for k = 0, k < 4, k += 1
        corner := (k == 1 || k == 2 ? TILESX + 1 : 0) + (k >= 2 ? 1 : 0)
        lda scrxlo + corner,y
        sta vxl + k
        lda scrxhi + corner,y
        sta vxh + k
        lda scrylo + corner,y
        sta vyl + k
        lda scryhi + corner,y
        sta vyh + k
        .next
        ; monotone in y? If back left and front right are both above, or both below, front left and
        ; back right, two triangles instead (ref/lander.py split)
        #below 0, 1             ; y0 < y1 ?
        bpl mlow
        #below 2, 1
        bpl mquad
        #below 0, 3
        bpl mquad
        #below 2, 3
        bpl mquad
        bmi tsplit
mlow    #below 1, 0
        bpl mquad
        #below 1, 2
        bpl mquad
        #below 3, 0
        bpl mquad
        #below 3, 2
        bmi tsplit
mquad   jsr tri_draw
        jmp tnext
tsplit  lda fl
        sta face_index
        clc
        adc #TILESX + 1
        sta face_index + 1
        adc #1
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
        lda face_index + 2
        sta face_index + 1
        lda fl
        clc
        adc #1
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
tnext   inc tcol
        lda tcol
        cmp #TILESX
        beq +
        jmp tcoll
+       lda krow
        cmp c_srow
        bne +
        jsr draw_shadow
        jsr plume_draw          ; behind the craft
        jsr draw_craft
+       dec krow
        bmi +
        jmp trowl
+       jmp fuel_bar

; ------------------------------------------------------------ the craft
; rotation, camera height (c_camh), shadow points and the tile row to draw them after
craft_setup
        jsr craft_matrix
        jsr craft_rotate
        jsr craft_light
        lda #255
        sta c_zmin
        lda #0
        sta c_i
cshad   ldx c_i
        lda c_rz + C_NVERT,x    ; z8 = z >> 1, and 1/z there
        cmp #$80
        ror a
        sta c_z8
        clc
        adc #64
        cmp c_zmin
        bcs +
        sta c_zmin
+       tay
        lda c_recip,y
        sta c_rc
        lda c_rx + C_NVERT,x
        cmp #$80
        ror a
        sta c_cx
        lda fz
        clc
        adc #C_SHIPREL
        clc
        adc c_z8
        tay
        lda fx
        clc
        adc #64
        clc
        adc c_cx
        jsr ground
        sta c_tmp
        lda c_camh              ; y = CY + ((camh - g) * r >> 7)
        sec
        sbc c_tmp
        ldy c_rc
        jsr umul
        lda c_i
        clc
        adc #NCORN
        tax
        lda prod
        asl a
        lda prod + 1
        rol a
        tay
        lda #0
        rol a
        sta scryhi,x
        tya
        clc
        adc #SCR_CY
        sta scrylo,x
        bcc +
        inc scryhi,x
+       lda c_cx                ; x = CX +- (|x| * r >> 7)
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda prod
        asl a
        lda prod + 1
        rol a                   ; below 128: the shadow is narrow
        jsr put_x
        inc c_i
        lda c_i
        cmp #4
        beq +
        jmp cshad
+       lda c_zmin              ; row of the nearest point
        clc
        adc #C_SHIPREL - 64
        clc
        adc fz
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        sta c_srow
        rts

; screen x of point X: CX + A or CX - A by the sign of c_cx
put_x   bit c_cx
        bpl +
        eor #$ff
        sec
        adc #SCR_CX             ; CX - A
        sta scrxlo,x
        lda #0
        sta scrxhi,x
        rts
+       clc
        adc #SCR_CX
        sta scrxlo,x
        lda #0
        rol a
        sta scrxhi,x
        rts

; the shadow quad as two triangles, black
draw_shadow
        lda pidtab + CRAFT_BLACK
        sta tpat
        lda #NCORN
        sta face_index
        lda #NCORN + 1
        sta face_index + 1
        lda #NCORN + 2
        sta face_index + 2
        sta face_index + 3
        jsr tri_face
        lda #NCORN + 2
        sta face_index + 1
        lda #NCORN + 3
        sta face_index + 2
        sta face_index + 3
        jmp tri_face

draw_craft
        ldx #C_NVERT - 1
cproj   stx c_i
        lda c_rz,x
        cmp #$80
        ror a
        clc
        adc #64
        tay
        lda c_recip,y
        sta c_rc
        lda c_ry,x              ; y = CY + ((2 * below + y) * r >> 8) + yoff
        clc
        adc c_rb2
        ldy c_rc
        jsr umul
        ldx c_i
        lda prod + 1
        clc
        adc c_yoff              ; (small: no carry)
        clc
        adc #SCR_CY
        sta scrylo + NCRAFT,x
        lda #0
        rol a
        sta scryhi + NCRAFT,x
        lda c_rx,x
        sta c_cx
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy c_rc
        jsr umul
        lda c_i
        clc
        adc #NCRAFT
        tax
        lda prod + 1            ; |x| * r >> 8
        jsr put_x
        ldx c_i
        dex
        bpl cproj

        lda #0
        sta c_i
cface   ldx c_i
        lda c_fa,x
        clc
        adc #NCRAFT
        sta face_index
        lda c_fb,x
        adc #NCRAFT
        sta face_index + 1
        lda c_fc,x
        adc #NCRAFT
        sta face_index + 2
        sta face_index + 3
        ; visible: (p1 - p0) x (p2 - p0) > 0; the differences are small
        ldx face_index + 2
        ldy face_index
        lda scrylo,x
        sec
        sbc scrylo,y
        sta c_tmp
        ldx face_index + 1
        lda scrxlo,x
        sec
        sbc scrxlo,y
        ldy c_tmp
        jsr smul
        lda prod
        sta c_r0
        lda prod + 1
        sta c_r0 + 1
        ldx face_index + 2
        ldy face_index
        lda scrxlo,x
        sec
        sbc scrxlo,y
        sta c_tmp
        ldx face_index + 1
        lda scrylo,x
        sec
        sbc scrylo,y
        ldy c_tmp
        jsr smul
        lda c_r0
        sec
        sbc prod
        sta c_r0
        lda c_r0 + 1
        sbc prod + 1
        bmi cfnext
        ora c_r0
        beq cfnext
        ldx c_i
        lda c_ffix,x
        bne cfpat
        lda c_light             ; lit face: normal . light
        sta c_dot
        lda c_light + 1
        sta c_dot + 1
        lda c_light + 2
        sta c_dot + 2
        ldy c_fny,x
        lda c_fnz,x
        sta c_tmp
        lda c_fnx,x
        ldx c_tmp
        jsr cdot
        tay
        lda c_litpat,y
cfpat   tax
        lda pidtab,x
        sta tpat
        jsr tri_face
cfnext  inc c_i
        lda c_i
        cmp #C_NFACE
        beq +
        jmp cface
+       rts

        .include "../lib/math.asm"

; ------------------------------------------------------------ data
m_x0    .byte 0                 ; the craft's rotation matrix (craft_math.asm)
m_x1    .byte 0
m_x2    .byte 0
m_y1    .byte 0
m_y2    .byte 0
m_z0    .byte 0
m_z1    .byte 0
m_z2    .byte 0
c_st    .byte 0
c_ct    .byte 0
c_sy    .byte 0
c_cy    .byte 0
c_z1    .byte 0
c_z2    .byte 0
c_light .fill 3, 0
c_dot   .fill 3, 0
c_va    .byte 0
c_vb    .byte 0
c_vc    .byte 0
c_rx    .fill C_NALL, 0
c_ry    .fill C_NALL, 0
c_rz    .fill C_NALL, 0

face_index .fill 4, 0
scrxlo  .fill NCRAFT + C_NVERT
scrxhi  .fill NCRAFT + C_NVERT
scrylo  = $0300                 ; (kept out of the program: it is written before it is read)
        .cerror NCRAFT + C_NVERT > 256, "scrylo does not fit its page"
scryhi  .fill NCRAFT + C_NVERT

        .include "land.inc"

low_load                        ; these load into the picture: copied before it is cleared
        .logical $0400
        .include "land_low.inc"
        .fill $0800 - *, 0
        .here
high_load
        .logical $f000
        .include "land_hi.inc"
        .cerror * != $fd00, "copy_data copies thirteen pages of tables"
        .here
        .include "land_map.inc"

; the polygon filler runs in the RAM under the I/O: only draw_land calls it, with $01 = $34
TRI     = $d300                 ; past the map window ($d000) and the exhaust ($d200)
tri_load
        .logical TRI
        .include "tri.asm"
tri_end
        .here
TRIPAGES = (tri_end - TRI + 255) / 256
        .cerror TRI + TRIPAGES * 256 > $e000, "the polygon filler does not fit under the I/O"

; ------------------------------------------------------------ start-up, run once before the picture
start_up
        lda #$2f                ; CPU port direction, as the KERNAL leaves it
        sta $00
        jsr copy_data           ; before the picture is cleared: they load there
        jsr qtab_init
        jsr reu_init
        ldx #SCRBOT
-       lda #255
        sta oldmin - 1,x
        lda #0
        sta oldmax - 1,x
        dex
        bne -
        sta barcol
        sta barcol2
        sta barnow
        sta black
        sta nosync
        sta vbl
        sta lastvbl
        sta late
        jsr fly_start
        lda #$ff
        sta joyinj
        lda #2
        sta hold
        lda #8
        sta phase
        jmp booted

; the tables to $0400 and $f000, the polygon filler to TRI
copy_data
        lda #$34
        sta $01
        ldx #0
-
        .for page = 0, page < 4, page += 1
        lda low_load + page * 256,x
        sta $0400 + page * 256,x
        .next
        .for page = 0, page < 13, page += 1
        lda high_load + page * 256,x
        sta $f000 + page * 256,x
        .next
        .for page = 0, page < TRIPAGES, page += 1
        lda tri_load + page * 256,x
        sta TRI + page * 256,x
        .next
        inx
        beq +
        jmp -
+       lda #$35
        sta $01
        rts

qtab_init
        #qtabinit

reu_init
        #reuinit
        .cerror * > $d000, "the program loads into the I/O"
        .cerror low_load > BUF * 256, "code and tables overlap the picture"
