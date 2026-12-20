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
; Memory: code and tables $0801-$3fff, the picture $4000-$cfff, under the I/O the world's window $d000, the exhaust $d200 and the drawing code $d278
; (RAM under the I/O: $01 = $34 while drawing; the world itself is in the REU, which the program
; needs), slope table $e000, multiply and 1/z tables $f000-$faff,
; the last two of those pages are the span patterns, extents $fd00-$ff5f, row counts $0200, the text screen $0400-$047f and more tables $0480-$07ff, the characters up to $3fff.

        .weak
TEST    = 0
STOPAT  = -1
        .endweak

TURBO   = $8f
XBIG    = 1             ; poly16.asm: x is 16 bit
SCRW    = 320
SCRBOT  = 144
CLIPTOP = HUD_H         ; nothing is drawn above this row: the buffer's rows up there are not
CLIPBOT = SCRBOT        ; shown, and code and tables lie in their pages, so clear_all clears the
FULLFROM = HUD_H        ; rows from here on only, and the picture starts with this one
FIRSTROW = HUD_H
TEXTMODE = 1            ; the bar and the gauge are the VIC's text around the picture (engine.asm)
PICREG  = $d021
QTAB    = $e000
OCCLUDE = 0
FLY     = 1             ; flight.asm; craft_math.asm: fire does not mask a direction
CRAFT_ONE = 1         ; craft_math.asm: a barrel's tip alone (shots.asm)
ENGFILL = 0             ; engine.asm: its own filler is not used, tri.asm writes the spans
INNER   = 1             ; engine.asm: do not clear what innl .. innr says will be drawn over
BOOT    = 0
DOT3    = 0             ; lib/math.asm: this program does not use its dot product
SHOWFPS = 0
JOY     = 1
CRAFT   = 1

LINES   = SCRBOT - FIRSTROW
TOPLINE = 62
LINECYC = 3969          ; a raster line of PAL, 63 cycles of 63 CPU cycles; NTSC's 65: start.asm
X0WAIT  = 1036
LINEWAIT = 502 - 11     ; less the write of $d011 in every line (engine.asm)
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

IMAGE   = 1                     ; lib/init.asm: the loaded program to the REU (bank 2 from IMAGE_AT)
IMAGE_AT = $2000                ; (the demo's tape lies below it)
WARM    = DEMOV + 5             ; 1: started again from the REU, not loaded (outside the image); 2: to the
                                ; victory scene first, 3: to the high scores first
        .cerror WARM >= $0300, "WARM does not fit page 2"

        .include "../lib/zp.asm"
        .include "../lib/init.asm"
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
        lda wticks              ; ticks of the world: two a picture (PAL's two video frames);
        sta tleft               ; in NTSC as many as keep 50 a second
        jsr pots                ; (guns.asm) the second button, before the keyboard is read
-       jsr step
        dec tleft
        bne -
        jsr sound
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
        ldx ntsc
        beq +
        jsr ntsc_ticks
+       sta lastvbl
.fi
phase2
.if !TEST
        lda barcol2
        sta barnow
        sta $d020
.fi
        jsr show_picture
        jsr radar_draw
        jsr hud_update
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
        .include "guns.asm"
        .include "objects.asm"
        .include "saucers.asm"
        .include "mission.asm"
        .include "sound.asm"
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
        lda #0                  ; (whole: draw_pulled, craft_boom in saucers.asm, halves its points)
        sta sc_shr
draw_pulled
        ldx #C_NVERT - 1
cproj   stx c_i
        lda c_rz,x
        jsr sc_sh
        cmp #$80
        ror a
        clc
        adc #64
        tay
        lda c_recip,y
        sta c_rc
        lda c_ry,x              ; y = CY + ((2 * below + y) * r >> 8) + yoff
        jsr sc_sh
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
        jsr sc_sh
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

        lda #0                  ; the barrels behind the craft
        jsr barrels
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
+       lda #$80                ; and those before it
        jmp barrels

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

face_index .fill 4, 0

ntsc    .byte 0         ; 1: the machine's video is NTSC (start.asm)
wticks  .byte 2         ; ticks of the world in the next picture
tickacc .byte 0         ; NTSC: sixths of a tick left over
tleft   .byte 0

; NTSC's frames come 60 a second, the world runs at 50 ticks a second as in PAL: five sixths of a
; tick a video frame. A = vbl (kept); the picture took vbl - lastvbl frames.
ntsc_ticks
        pha
        sec
        sbc lastvbl
        cmp #4
        bcc +
        lda #3                  ; (the first picture: no time to catch up)
+       sta wticks
        asl a
        asl a
        adc wticks              ; 5 a frame
        adc tickacc
        ldx #255
        sec
-       inx
        sbc #6
        bcs -
        adc #6
        sta tickacc
        stx wticks
        pla
        rts
scrylo  = $0300                 ; (kept out of the program: it is written before it is read)
        .cerror NCRAFT + C_NVERT + 4 > 256, "scrylo does not fit its page"

; variables that need no image lie in the holes of engine.asm's alignment
scrxlo  .fill NCRAFT + C_NVERT + 4, 0
scrxhi  .fill NCRAFT + C_NVERT + 4, 0

; RESTORE (the NMI): with RUN/STOP down, the start again; else nothing (port A back as it was)
nmi_stop
        pha
        lda $01
        pha
        lda #$35
        sta $01
        lda #$7f                ; column 7: RUN/STOP is its row 7
        sta $dc00
        lda $dc01
        bpl restart             ; (bit 7 low: down)
        lda #$bf                ; (as buttons leaves it)
        sta $dc00
        pla
        sta $01
        pla
        rti

; A game is over, A = 2: won, 3: lost. Its points stay in page 2, then as restart
game_over
        ldx m_score
        stx FSCORE
        ldx m_score + 1
        stx FSCORE + 1
        .byte $2c               ; bit: skip the next instruction
; back to the start screen: silence, the program as it was loaded from the REU, its start again
restart lda #1
        sta WARM                ; the start screen at once: the turbo is on already
        sei
        ldx #$ff
        txs
        lda #$35
        sta $01
        lda #$0b                ; display off
        sta $d011
        lda #0
        sta $d01a               ; no raster interrupt
        sta demo
        ldx #$18
-       sta $d400,x
        dex
        bpl -
        ldx #8
-       lda image_regs,x
        sta $df02,x
        dex
        bpl -
        lda #$91                ; REU -> C64, now (this code comes back as it is)
        sta $df01
        jmp start_warm

; the REU's registers $df02 .. $df0a for the image: from $0801, bank 2 at IMAGE_AT, the whole program
image_regs
        .word $0801, IMAGE_AT
        .byte 2
        .word image_end - $0801
        .byte 0, 0

region1_end
        .cerror * > $4000 - 8 * HUD_CHARS, "the code runs into the character set by ", * - ($4000 - 8 * HUD_CHARS)
        .fill $4000 - 8 * HUD_CHARS - *, 0
        .include "land_font.inc"        ; the VIC's characters, up to $3fff
; from here on in the pages of the landscape's top rows
        .include "land.inc"
        .include "land_hud.inc"         ; the game's tables
        .include "sound_hud.asm"
        .include "land_obj.inc"         ; the objects' tables
        .include "shots.asm"            ; the shots: code and data
        .include "saucer_hit.asm"       ; the saucers are solid

prog_end
        .cerror * > (BUF + HUD_H) * 256, "the program runs into the landscape's rows"

low_load                        ; these load into the picture: copied before it is cleared
        .logical $0400
        .include "land_low.inc"
low_end
        .fill $0800 - *, 0
        .here
high_load
        .logical $f000
        .include "land_hi.inc"
        .cerror * != $fd00, "copy_data copies thirteen pages of tables"
        .here

; The polygon filler and the terrain's drawing run in the RAM under the I/O: they are called only
; from the main loop's phase 1, with $01 = $34. Their image is in the picture's memory and is
; copied by copy_data.
TRI     = $d278                 ; past the map window ($d000) and the exhaust ($d200)
tri_load
        .logical TRI
        .include "tri.asm"
        .include "draw.asm"
        .dsection sc_tri
scryhi                          ; (no image: it is written before it is read)
        .here
TRIPAGES = (scryhi - TRI + 255) / 256
        .cerror scryhi + NCRAFT + C_NVERT + 4 > $e000, "the drawing does not fit under the I/O"
        .cerror TRI + TRIPAGES * 256 > $e000, "the copy of the drawing runs past the I/O"

        .include "start.asm"
        .include "hiscore.asm"

; The world's heights are unpacked over everything up to here, once the tables are copied and the start
; screen is gone. What start_up still needs then comes after them.
world_data = $4c00
        .cerror world_data < prog_end, "the world is unpacked over the program"
        .cerror * > world_data + $4000, "the start screen runs past the world's place by ", * - world_data - $4000
        .fill world_data + $4000 - *, 0

; ------------------------------------------------------------ start-up, run once before the picture
; from start (lib/init.asm): the program as it was loaded, nothing in it has changed yet, to bank 2 of the REU
cold_start
        ldx #8
-       lda image_regs,x
        sta $df02,x
        dex
        bpl -
        lda #$90                ; C64 -> REU, now
        sta $df01
        lda #0
        sta WARM                ; the start screen takes its time: the turbo comes later
start_warm                      ; (restart: the start again from that image)
        lda WARM
        cmp #2
        bne +
        jmp scene_go
+       #start_rest
start_up
        lda #$2f                ; CPU port direction, as the KERNAL leaves it
        sta $00
        lda #<nmi_stop          ; RESTORE: with RUN/STOP down, the start again
        sta $fffa
        lda #>nmi_stop
        sta $fffb
.if !TEST
        lda WARM
        cmp #3
        bne +
        lda #1
        jsr hiscore             ; a game is over
+       jsr check_machine       ; the start screen (start.asm)
        jsr set_timing
.fi
        lda #$bf                ; port A at rest as buttons (guns.asm) leaves it: the start screen's keyboard
        sta $dc00               ; scan must not be what the first look at the second button sees
        jsr copy_data           ; before the picture is cleared: they load there
        jsr qtab_init
        lda #<world_pack
        sta up_src
        lda #>world_pack
        sta up_src + 1
        lda #<world_data
        sta up_dst
        lda #>world_data
        sta up_dst + 1
        jsr unpack
        jsr reu_init
        jsr low_init            ; the low code (lowcode.asm) and the demo's tape (reu_init works in page 3)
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
        sta spin
        sta spinh
        sta sc_hit
        jsr game_new
        lda #$ff
        sta joyinj
        lda #2
        sta hold
        lda #8
        sta phase
        jsr copy_rects          ; last: the bar's rows are clear_all's no longer
        jmp booted

; the tables to $0400 and $f000, the code under the I/O to TRI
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

; the code for the stack's page, the tape to bank 2 of the REU
low_init
        ldx #0                  ; (more than 128 bytes: count up)
-       lda low1_load,x
        sta $0100,x
        inx
        cpx #low1_end - low1_load
        bne -
        ldx #low3_end - low3_load - 1
-       lda low3_load,x
        sta LOW3,x
        dex
        bpl -
        lda #0
        sta tp_cnt
        sta tp_lo
        sta tp_hi
        sta $df04               ; the REU's address 0 in bank 2
        sta $df05
        sta $df0a
        lda #2
        sta $df06
        lda #<tape_load
        sta $df02
        lda #>tape_load
        sta $df03
        lda #<(tape_end - tape_load)
        sta $df07
        lda #>(tape_end - tape_load)
        sta $df08
        lda #$90                ; C64 -> REU, now
        sta $df01
        rts

reu_init
        #reuinit

; the rectangles of the numbers on the pads go to the free bytes under the vectors
RECTS   = $ff60
rects_load
        .logical RECTS
        .include "land_rects.inc"
rects_end
        .cerror * > $fffa, "the rectangles run into the vectors"
        .here

copy_rects
        ldx #rects_end - RECTS
-       lda rects_load - 1,x
        sta RECTS - 1,x
        dex
        bne -
        lda #0                  ; the SID: silent, the voices' envelopes and the volume
        sta $d404
        sta $d40b
        sta $d412
        sta $d405
        sta $d40c
        sta $d413
        lda #$a6
        sta $d406
        lda #$08
        sta $d409
        lda #$f0
        sta $d40d
        lda #$f8
        sta $d414
        lda #$0f
        sta $d418
        ; the text around the picture: the digits of the score, the gauge's label and the craft's
        ; left halves white, their right halves cyan, every other cell black until mission.asm
        ldx #0
        txa
-       sta COLOUR,x
        sta COLOUR + $100,x
        sta COLOUR + $200,x
        sta COLOUR + $300,x
        inx
        bne -
        ldx #GK_TEXT
        lda #GK_WHITE
-       sta COLOUR - 1,x
        dex
        bne -
        ldx #2 * (GK_LIVES - 1)
        lda #GK_CYAN
-       sta COLOUR + GK_LIFE_COL + 1,x
        dex
        dex
        bpl -
        lda #GK_DGREY           ; the gauge's dark: $d022 (multicolour)
        sta $d022
        lda #0
        sta $d021
        lda $dd02               ; VIC bank 0
        ora #3
        sta $dd02
        lda $dd00
        ora #3
        sta $dd00
        lda #$1e                ; the screen at $0400, the characters at $3800
        sta $d018
        lda #$d8                ; 40 columns, multicolour (only the gauge's cells use it: colour RAM 8 up)
        sta $d016
        lda #$1b                ; text, 25 rows, display on
        sta $d011
        rts

; The game is won: the victory scene over the program, and in the stack's page what brings the game back.
scene_go
        ldx #size(back_code)
-       lda back_load - 1,x
        sta @w $00ff,x          ; (not the zero page, where it would wrap)
        dex
        bne -
        lda #<scene_pack
        sta up_src
        lda #>scene_pack
        sta up_src + 1
        lda #<$0801
        sta up_dst
        lda #>$0801
        sta up_dst + 1
        jsr unpack
        jmp $080d
back_load
        .logical $0100          ; (victory.asm jumps here)
back_code .block
        ldx #$ff
        txs
        lda #3                  ; the high scores next
        sta WARM
        ldx #8
-       lda regs,x
        sta $df02,x
        dex
        bpl -
        lda #$91                ; REU -> C64, now
        sta $df01
        jmp start_warm
regs    .word $0801, IMAGE_AT
        .byte 2
        .word image_end - $0801
        .byte 0, 0
        .bend
        .here

        .include "unpack.asm"
world_pack
        .binary "world.pack"
        .include "lowcode.asm"
tape_load
        .include "land_demo.inc"        ; the demo's tape, stashed into the REU by start_up
tape_end
; the victory scene (victory.asm), a program of its own
scene_pack
        .binary "victory.pack"
image_end
        .cerror * > $d000, "the program loads into the I/O"
        .cerror IMAGE_AT + image_end - $0801 > $10000, "the image does not fit bank 2"
        .cerror tape_end - tape_load > HS_REU, "the demo's tape runs into the high scores"
        .cerror HS_REU + HS_BYTES + 1 > IMAGE_AT, "the high scores run into the image"
