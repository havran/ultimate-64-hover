; Landscape measurement (step 1 of the hover game): a height map seen by a camera
; with a fixed orientation, drawn back to front as one quad per tile.
; ref/lander.py is the spec; run_lander_test.py compares the two pixel for pixel.
;
; Build switches (-D name=value):
;   TILESX, TILESZ  grid size in tiles (must match gen_lander.py)
;   CELLS=0|1  V1: 4 fixed colours / V2: colours per cell in screen RAM
;              (double buffered; a cell takes the class of its centre pixel)
;   CLEAR=0|1  0: clear the whole back buffer, 1: only the cells drawn the last
;              time this buffer was used
;   TEST=1     no VIC setup and no raster wait (py65 harness)
;   STARTFRAME=n first frame of the camera path
;   JOY=0|1    0: the camera follows the fixed path, 1: joystick in port 2 flies it
;              (fire + up/down: height, stops forwards/backwards). A 0 bit written to joyinj presses a
;              direction too (tests, or the Ultimate's API)
;   CRAFT=0|1  the player's craft in sprites with its shadow (craft.asm, gen_craft.py;
;              needs JOY=1)
;   FLY=0|1    thrust, gravity, landing and crashing (fly.asm; needs CRAFT=1): the
;              joystick turns and tilts the craft, fire is the engine
;   STOPAT=n   freeze after showing frame n (VICE screenshot check)
;   SHOWFPS=0|1 counter in the corner (default on, off with TEST)
;   FREERUN=1  start without waiting for the display (SPACE toggles)
;   BOOT=0|1   the start screen: what machine, is the turbo on (default on with FLY)
;   OBJECTS=0|1 boxes and pyramids standing on flat tiles (objects.asm, ref/lander_objects.py;
;              default on with FLY)
;   TURBO=v    value for the Ultimate speed register $d031, 0 = leave it alone
; Symbols are not case sensitive in 64tass: keep names distinct from lander.inc.

        .weak
TEST    = 0
STOPAT  = -1
STARTFRAME = 0
TURBO   = $8f
TILESX  = 12
TILESZ  = 10
CELLS   = 0
CLEAR   = 1
JOY     = 0
CRAFT   = 0
FLY     = 0
BOOT    = FLY && !TEST      ; the start screen (boot.asm)
OBJECTS = FLY               ; boxes and pyramids on the ground (objects.asm)
MUXTEST = 0                 ; 1: the multiplexer also shows a test scene (ref/lander_mux.py TEST_SCENE)
OCCLUDE = FLY               ; objects and land nearer than the craft hide it (craft.asm, cover)
PICFRAMES  = 1 + FLY           ; video frames per picture: 2 = 25 (PAL) or 30 (NTSC) fps, F1 switches to 1
        .endweak
        .cerror FLY && !CRAFT, "flying needs the craft"
        .cerror CRAFT && !JOY, "the craft needs the joystick camera"
COLOR   = 1                     ; fill.asm: column range per character row

; ------------------------------------------------------------ zero page (from $80)
; $80-$9e as in ship.asm: used by poly16.asm
ex0     = $80           ; edge end points, 16 bit signed
ey0     = $82
ex1     = $84
ey1     = $86
dy16    = $88           ; 2 bytes
slope   = $8a           ; 3 bytes, 16.8 signed
xa      = $8d           ; 3 bytes, 16.8 signed
dvd     = $90           ; 3 bytes: dividend, then quotient
remd    = $93           ; 2 bytes
endrow  = $95
sgn     = $96
pfirst  = $97           ; current polygon: face_index[pfirst .. plimit-1]
ymin16  = $98
ymax16  = $9a
ma      = $9c           ; 2 bytes: rows above the screen
plimit  = $9e
vk      = $9f
; landscape
camtx   = $a0           ; camera tile x, z
camtz   = $a1
fx      = $a2           ; camera fraction in world units
fz      = $a3
zk      = $a4           ; 2 bytes: depth of the corner row
recip   = $a6           ; 1/z of the row
sxacc   = $a7           ; 3 bytes: screen x << 8 of the corner, signed
step    = $aa           ; 2 bytes: x step per column << 8
hrow    = $ac           ; 2 bytes: height map row
mx      = $ae           ; map column
vi      = $af           ; corner being projected
ccount  = $b0
krow    = $b1
tcol    = $b2           ; index into colorder
fl      = $b3           ; front left corner of the tile
tilev   = $b4           ; tile map byte: class << 4 | level
trow    = $b5           ; 2 bytes: tile map row
ccol    = $b7           ; colour byte being painted
scrbase = $b8           ; screen RAM page of the back buffer
sptr    = $b9           ; 2 bytes
cend    = $bb
ccnt    = $bc
cc0     = $bd
cwid    = $be
rptr    = $c0           ; 2 bytes
dbase   = $c2           ; 0 or 50: lists of buffer A or B in dlist
fogj    = $c3           ; fog: rows from the back
; joystick camera (JOY=1)
camx    = $c4           ; 2 bytes: camera position, tile units in 8.8
camz    = $c6           ; 2 bytes
velx    = $c8           ; signed, tile units / 256 per frame
velz    = $c9
camhv   = $ca           ; camera height above the sea
joyinj  = $cb           ; ANDed into the joystick port: 0 bits press
joyval  = $cc           ; this frame's pressed directions, 1 bits
orow    = $fe           ; 2 bytes: object map row (OBJECTS=1)

        .include "lib/zp.asm"
        .include "lib/init.asm"
        lda #$2f                ; CPU port direction, as the KERNAL leaves it (VICE
        sta $00                 ; with stub ROMs starts with 0: $01 would not bank)
        lda #$35
        sta $01
        lda #STARTFRAME
        sta framecnt
        jsr land_colours
        jsr qtab_init           ; slopes of short edges
.if JOY
        lda #<CAMX0
        sta camx
        lda #>CAMX0
        sta camx+1
        lda #<CAMZ0
        sta camz
        lda #>CAMZ0
        sta camz+1
        lda #0
        sta velx
        sta velz
        lda #CAMH
        sta camhv
        lda #$ff
        sta joyinj
.fi
.if CRAFT
        jsr craft_init
.fi
.if FLY
        jsr fly_start
        jsr panel_init
        jsr plume_init
        jsr radar_init
.if !TEST && !COUNTER
        jsr mx_init
.fi
.fi

.if COUNTER && !TEST
        lda vbl                 ; the first picture counts its video frames from here
        sta lastvbl
.fi
main_loop
.if !TEST
        lda #2                  ; timing bar: red while rendering
        sta $d020
.fi
.if CLEAR
        jsr clear_dirty
.else
        jsr clear_back
.if CELLS
        jsr clear_cells
.fi
.fi
        jsr draw_land
.if CRAFT
        jsr craft_draw
.fi
.if FLY
        jsr plume_draw
        jsr shots_cut           ; the shots' blocks of the back buffer, cut where the land is nearer
        jsr panel_draw
.fi
.if COUNTER
        jsr fps_draw
.fi
.if !TEST
        lda #0
        sta $d020
        jsr wait_flip
.if FLY
        jsr craft_show
.fi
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
        inc framecnt
        jmp main_loop

        .include "lib/video.asm"
        .include "lib/math.asm"

; screen RAM of both buffers: the land colours, color RAM: colour %11
land_colours
        ldx #0
-       lda #CELL_LAND
        sta $4000,x
        sta $4100,x
        sta $4200,x
        sta $4300,x
        sta $c000,x
        sta $c100,x
        sta $c200,x
        sta $c300,x
        lda #COLOR3
        sta $d800,x
        sta $d900,x
        sta $da00,x
        sta $db00,x
        inx
        bne -
.if CUTROWS
        ldx #CUTROWS * 40       ; cut rows at the bottom: all colours black
        lda #0
-       sta $4000 + CUTCELL - 1,x
        sta $c000 + CUTCELL - 1,x
        sta $d800 + CUTCELL - 1,x
        dex
        bne -
.fi
        rts
CUTCELL = 1000 - CUTROWS * 40   ; first cell of the cut rows

; the camera's tile and the position in it, from camx and camz
cam_cells
        lda camx+1
        sta camtx
        ldy camx
        lda fract,y
        sta fx
        lda camz+1
        sta camtz
        ldy camz
        lda fract,y
        sta fz
        rts

; ------------------------------------------------------------ projection
; corner (TILESX + 1) * row + column (row 0 nearest): 16 bit screen x and y in
; scrx/scry. x = (CX << 8 - (HALFW + fx) * r + column * TILE * r) >> 8 by adding,
; y = CY + (CAMH - h) * r >> 8 by quarter squares with r patched in once per row.
draw_land
.if JOY
.if FLY
        jsr fly_ticks           ; the physics runs once per video frame: nsteps ticks per picture
.else
        jsr camera_move
.if CRAFT
        jsr craft_steer
.fi
.fi
        jsr cam_cells
.else
        ldx framecnt
        lda pathxhi,x
        sta camtx
        ldy pathxlo,x
        lda fract,y
        sta fx
        lda pathzhi,x
        sta camtz
        ldy pathzlo,x
        lda fract,y
        sta fz
.fi
.if CRAFT
        jsr craft_setup
.fi
        sec                     ; depth of corner row 0
        lda #<ZNEAR
        sbc fz
        sta zk
        lda #>ZNEAR
        sbc #0
        sta zk+1
        lda #0
        sta krow
        sta vi
prow    ldx zk                  ; r = 1/z of this row
        lda zk+1
        bne +
        lda recipz0,x
        jmp +++
+       cmp #1
        bne +
        lda recipz1,x
        jmp ++
+       lda recipz2,x
+       sta recip
.if OBJECTS
        ldx krow                ; objects: 1/z of every corner row
        sta rrow,x
.fi
        sta cm1+1               ; patch the row multiply
        sta cm3+1
        eor #$ff
        sta cm2+1
        sta cm4+1
        lda #TILE
        ldy recip
        jsr umul
        lda prod
        sta step
        lda prod+1
        sta step+1
        lda fx
        clc
        adc #HALFW
        ldy recip
        jsr umul
        sec                     ; sxacc = CX << 8 - (HALFW + fx) * r
        lda #0
        sbc prod
        sta sxacc
        lda #SCR_CX
        sbc prod+1
        sta sxacc+1
        lda #0
        sbc #0
        sta sxacc+2
        lda camtz               ; height map row (camtz + krow) & mask
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta hrow
        lda maprowhi,x
        clc
        adc #>HMAP
        sta hrow+1
        lda camtx               ; first map column camtx - TILESX/2
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta mx
        lda #TILESX + 1
        sta ccount
pcol    ldy mx
        sec
.if CRAFT
        lda c_camh
.elsif JOY
        lda camhv
.else
        lda #CAMH
.fi
        sbc (hrow),y
        tay
        sec
cm1     lda sqlo,y              ; patched: (CAMH - h) * r >> 8
cm2     sbc negsqlo,y
cm3     lda sqhi,y
cm4     sbc negsqhi,y
        ldx vi
        clc
        adc #<SCR_CY
        sta scrylo,x
.if SCR_CY < 0
        lda #0                  ; carry clear: the sum went below 0
        sbc #0
.else
        lda #0
        adc #0
.fi
        sta scryhi,x
        lda sxacc+1
        sta scrxlo,x
        lda sxacc+2
        sta scrxhi,x
        clc
        lda sxacc
        adc step
        sta sxacc
        lda sxacc+1
        adc step+1
        sta sxacc+1
        lda sxacc+2
        adc #0
        sta sxacc+2
        inx
        stx vi
        lda mx
        clc
        adc #1
        and #MAPMASK
        sta mx
        dec ccount
        bne pcol
        clc                     ; next row: z += TILE
        lda zk
        adc #TILE
        sta zk
        lda zk+1
        adc #0
        sta zk+1
        inc krow
        lda krow
        cmp #TILESZ + 1
        beq tiles
        jmp prow

; ------------------------------------------------------------ tiles
; rows from the back to the front; in a row the outer tiles first (colorder)
tiles
.if OBJECTS
        lda camtx               ; map column of the leftmost visible tile
        sec
        sbc #TILESX / 2
        and #MAPMASK
        sta ocol0
.fi
.if CELLS
        lda backhi
        and #$80
        ora #$40                ; $4000 (buffer A) or $c000 (buffer B)
        sta scrbase
.fi
        ldx #24                 ; column range per character row: none yet
-       lda #255
        sta rowmin,x
        lda #0
        sta rowmax,x
        dex
        bpl -
        lda #0
        sta pfirst
        lda #4
        sta plimit
        lda #TILESZ - 1
        sta krow
trowl   lda camtz
        clc
        adc krow
        and #MAPMASK
        tax
        lda maprowlo,x
        sta trow
        lda maprowhi,x
        clc
        adc #>TMAP
        sta trow+1
.if OBJECTS
        jsr ob_scan_row         ; X = map row: which visible column has an object
.fi
        ; fog step of this row: (TILESZ - 1 - krow) * 16 / FOGROWS + fz >> FOGSHIFT
        ; in the last FOGROWS rows, else 16 (none); patch the row's level table
        lda #TILESZ - 1
        sec
        sbc krow
        ldx #16
        cmp #FOGROWS
        bcs +
.if FOGROWS == 2
        asl a
.fi
        asl a
        asl a
        sta fogj
        lda fz
        .rept FOGSHIFT
        lsr a
        .endrept
        clc
        adc fogj
        tax
+       lda fogrowlo,x
        sta flevel_get+1
.if OBJECTS
        sta ob_fog+1
.fi
        lda fogrowhi,x
        sta flevel_get+2
.if OBJECTS
        sta ob_fog+2
.fi
        lda #0
        sta tcol
tcoll   ldx tcol
        lda colorder,x
        tax                     ; X = column c
.if OBJECTS
        stx ocol
.fi
        ldy krow
        clc
        adc rowbase,y
        sta fl
        txa                     ; map column camtx - TILESX/2 + c
        clc
        adc camtx
        sec
        sbc #TILESX / 2
        and #MAPMASK
        tay
        lda (trow),y
        sta tilev
        and #15
        tax
flevel_get
        lda fogtab,x            ; patched per row: fogged level
        sta level
        lda fl                  ; one quad: front left, back left, back right,
        sta face_index          ; front right
        clc
        adc #1
        sta face_index+3
        adc #TILESX
        sta face_index+1
        adc #1
        sta face_index+2
        jsr monotone            ; carry clear: two triangles
        bcc tsplit
        lda #4
        sta plimit
        jsr draw_polyn
.if CELLS
        jsr paint
.fi
        jmp tnext
tsplit  lda #3                  ; front left, back left, back right
        sta plimit
        jsr draw_polyn
.if CELLS
        jsr paint
.fi
        lda face_index+2        ; front left, back right, front right
        sta face_index+1
        lda face_index+3
        sta face_index+2
        jsr draw_polyn
.if CELLS
        jsr paint
.fi
tnext
.if OBJECTS
        ldy ocol                ; an object stands on this tile
        lda okind,y
        beq +
        jsr draw_object
+
.fi
        inc tcol
        lda tcol
        cmp #TILESX
        beq +
        jmp tcoll
+
.if CRAFT
        lda krow
        cmp c_srow
        bne noshadow
        jsr draw_shadow
.if OCCLUDE
        lda #1                  ; from here on every polygon is nearer than the craft
        sta mk_on
.fi
noshadow
.fi
.if FLY
        jsr shots_row           ; the shots in this tile row: what is drawn from now on hides them
.fi
        dec krow
        bmi +
        jmp trowl
+
.if OCCLUDE
        lda #0
        sta mk_on
.fi
.if FLY
        lda #0
        sta sk_on
.fi
        ; remember the drawn cells for clearing this buffer next time
        jsr set_dbase
        ldx #24
-       txa
        clc
        adc dbase
        tay
        lda rowmin,x
        sta dlist,y
        lda rowmax,x
        sta dlist+25,y
        dex
        bpl -
        rts

; Carry clear if the quad face_index (fl, bl, br, fr) is not monotone in y: bl and
; fr both strictly below or both strictly above fl and br (ref/lander.py split()).
; The filler takes an edge's side from its direction, such a quad would leave rows
; unfilled.
monotone
        ldx face_index          ; fl < bl ?
        ldy face_index+1
        jsr ylt
        bpl mlow
        ldx face_index+2        ; br < bl, fl < fr, br < fr: all of bl, fr below
        jsr ylt
        bpl mquad
        ldy face_index+3
        jsr ylt
        bpl mquad
        ldx face_index
        jsr ylt
        bpl mquad
        clc
        rts
mlow    ldx face_index+1        ; bl < fl, bl < br, fr < fl, fr < br: both above
        ldy face_index
        jsr ylt
        bpl mquad
        ldy face_index+2
        jsr ylt
        bpl mquad
        ldx face_index+3
        jsr ylt
        bpl mquad
        ldy face_index
        jsr ylt
        bpl mquad
        clc
        rts
mquad   sec
        rts

; N set if scry[X] < scry[Y] (16 bit signed, no overflow: |y| < 512)
ylt     lda scrylo,x
        cmp scrylo,y
        lda scryhi,x
        sbc scryhi,y
        rts

; dbase = 0 (buffer A) or 50 (buffer B)
set_dbase
        lda #0
        bit backhi
        bpl +
        lda #50
+       sta dbase
        rts

.if CELLS
; the cells whose centre pixel (4c+2, 4r+2) the last quad covered get its class
paint   lda ymin
        cmp ymax
        bcc +
        rts                     ; nothing drawn
+       lda tilev
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda cellbyte,x
        sta ccol
        lda #2                  ; first row y >= ymin with y & 3 = 2
        sec
        sbc ymin
        and #3
        clc
        adc ymin
        tax
pline   cpx ymax
        bcs pdone
        ldy right,x
        lda xc1,y
        sta cend
        ldy left,x
        lda xc1,y
        cmp cend
        bcs pnext               ; no centre inside
        pha
        txa
        lsr a
        lsr a
        tay
        lda scrrowlo,y
        sta sptr
        lda scrrowhi,y
        clc
        adc scrbase
        sta sptr+1
        pla
        tay
        lda ccol
-       sta (sptr),y
        iny
        cpy cend
        bne -
pnext   inx
        inx
        inx
        inx
        jmp pline
pdone   rts
.fi

; ------------------------------------------------------------ joystick camera
.if JOY
; one frame of camera movement (ref/lander.py camera_step)
camera_move
        lda #$ff                ; port A all high: the joystick pulls lines low
        sta $dc00
        lda $dc00
        and joyinj
        eor #$ff
        sta joyval              ; bit 0 up, 1 down, 2 left, 3 right, 4 fire
        lsr a
        lsr a
        and #3                  ; bit 0 left, bit 1 right
        tax
        lda velx
        jsr axis
        sta velx
        lda joyval
        and #16
        bne cheight
        lda joyval
        and #3                  ; bit 0 up, bit 1 down
        tay
        ldx zbits,y
        jmp zmove
cheight lda #0                  ; fire: no flight forwards or backwards
        sta velz
        lda joyval
        lsr a
        bcc notup
        lda camhv
        clc
        adc #HSTEP
        cmp #CAMH_MAX
        bcc seth
        lda #CAMH_MAX
seth    sta camhv
        jmp move
notup   lsr a
        bcc move
        lda camhv
        sec
        sbc #HSTEP
        cmp #CAMH_MIN
        bcs seth
        lda #CAMH_MIN
        bne seth
zmove   lda velz
        jsr axis
        sta velz
move    ldx #0                  ; position += sign extended velocity
        lda velx
        bpl +
        dex
+       clc
        adc camx
        sta camx
        txa
        adc camx+1
        sta camx+1
        ldx #0
        lda velz
        bpl +
        dex
+       clc
        adc camz
        sta camz
        txa
        adc camz+1
        sta camz+1
        rts

; A = velocity, X: bit 0 = push negative (wins), bit 1 = positive, 0 = drag
axis    cpx #0
        beq adrag
        cpx #2
        beq apos
        sec
        sbc #ACCEL
        bpl +
        cmp #256-VMAX
        bcs +
        lda #256-VMAX
+       rts
apos    clc
        adc #ACCEL
        bmi +
        cmp #VMAX
        bcc +
        lda #VMAX
+       rts
adrag   cmp #0
        beq +
        bmi aneg
        sec
        sbc #DRAG
        rts
aneg    clc
        adc #DRAG
+       rts

zbits   .byte 0, 2, 1, 1        ; joystick up/down bits -> axis input
.fi

; ------------------------------------------------------------ clear
.if CLEAR
; clear the cells that the last frame in this buffer drew, row by row
clear_dirty
        jsr set_dbase
.if CELLS
        lda backhi
        and #$80
        ora #$40
        sta scrbase
.fi
        lda #24
        sta ccnt
cdloop  lda ccnt
        clc
        adc dbase
        tay
        lda dlist+25,y          ; last column
        cmp dlist,y             ; untouched rows have max 0 < min 255
        bcs +
        jmp cdnext
+       sec
        sbc dlist,y
        sta cwid
        lda dlist,y
        sta cc0
        ldx ccnt
.if CELLS
        ; the cells' colour back to land
        lda scrrowlo,x
        clc
        adc cc0
        sta sptr
        lda scrrowhi,x
        adc scrbase
        sta sptr+1
        ldy cwid
        lda #CELL_LAND
-       sta (sptr),y
        dey
        bpl -
.fi
        txa
        asl a
        asl a
        tay                     ; y = first logical row of the character row
        ldx cc0
        lda colofs,x
        clc
        adc rowlo,y
        sta rptr                ; first byte of the run, a multiple of 8
        lda rowhi,y
        adc colhi,x
        adc backhi
        .for i in range(8)
        sta cstores + i*3 + 2   ; high bytes of the eight stores
        .next
        lda rptr
        clc
        .for i in range(8)
        sta cstores + i*3 + 1
        .if i < 7
        adc #1                  ; no carry out of a multiple of 8
        .fi
        .next
        lda cwid
        cmp #32
        bcc csmall
        sbc #32                 ; more than 32 cells: the ones past 256 bytes first
        asl a
        asl a
        asl a
        tax
        .for i in range(8)
        inc cstores + i*3 + 2
        .next
        jsr crun
        .for i in range(8)
        dec cstores + i*3 + 2
        .next
        lda #31
csmall  asl a
        asl a
        asl a
        tax
        jsr crun
cdnext  dec ccnt
        bmi +
        jmp cdloop
+       rts

; clear cells X/8 .. 0 of the run; the store addresses are patched
crun    sec
cagain  lda #0
cstores
        .for i in range(8)
        sta $ffff,x
        .next
        txa
        sbc #8
        tax
        bcs cagain
        rts

.elsif CELLS
; every cell of the back buffer's screen RAM back to land
cellfill .macro
        ldx #250
-       sta \1-1,x
        sta \1+250-1,x
        sta \1+500-1,x
        sta \1+750-1,x
        dex
        bne -
.if CUTROWS
        ldx #CUTROWS * 40       ; the cut rows stay black
        lda #0
-       sta \1+CUTCELL-1,x
        dex
        bne -
.fi
        rts
        .endm

clear_cells
        lda #CELL_LAND
        bit backhi
        bmi +
        #cellfill $4000
+       #cellfill $c000
.fi

        .include "poly16.asm"
        .include "lib/fill.asm"
        .include "lib/fps.asm"
.if OBJECTS
        .include "objects.asm"
.fi

face_index .fill 4
rowmin  .fill 25
rowmax  .fill 25
dlist   .fill 25, 255           ; cells drawn the last time: first column per
        .fill 25, 0             ; character row, last column; buffer A, then B
        .fill 25, 255
        .fill 25, 0
NPOINTS = NCORN + 4 * CRAFT + 8 * OBJECTS     ; with the craft: the shadow's four corners, with
                                ; objects: footprint and top (or apex) of the current one
scrxlo  .fill NPOINTS
scrxhi  .fill NPOINTS
scrylo  .fill NPOINTS
scryhi  .fill NPOINTS

        .include "lander.inc"
        .cerror GEN_TILESX != TILESX || GEN_TILESZ != TILESZ, "run gen_lander.py with the same grid size"
        .cerror * > $4000, "code and data overlap the screen at $4000"
.if FLY
        .include "radar.asm"            ; low in memory, not in the VIC bank: that is full
        .include "panel.inc"            ; the panel's font and labels
        .include "shots_data.asm"       ; the variables of the shots
        .cerror * > $4000, "the radar code runs into the VIC bank"
.fi
.if CRAFT
        * = $4600               ; above the sprites of buffer A, below its bitmap
.if FLY
        .include "mux_shapes.inc"       ; sprite blocks 24 .. 32 (the same in buffer B at $c600)
.fi
        .include "craft.asm"
.if FLY
        .include "fly.asm"
        .include "panel.asm"
        .include "plume.asm"
.fi
        .cerror * > $6000, "the craft code overlaps the bitmap at $6000"
.fi
        .include "lander_map.inc"
.if FLY
        * = $b000
        .include "radar.inc"            ; the packed map for the radar, 1 KB
        * = $c600               ; bank 3 between the sprites and the I/O area
        .include "mux_shapes.inc"
        .include "mux.asm"
        .cerror * > $d000, "the multiplexer runs into the I/O area"
        * = $b400               ; bank 2: the VIC does not see it, so the code that needs no sprite blocks lives here
.if BOOT
        .include "boot.asm"             ; start screen, runs once
.fi
        .include "shots.asm"
        .cerror * > $c000, "boot and shots run into buffer B"
.fi
