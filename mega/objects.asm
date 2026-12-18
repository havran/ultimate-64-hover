; Trees, houses, towers and rocks on the landscape (spec: mega/objects.py). Where they stand is
; computed from the tile's place in the world; they are drawn right after their tile, from the
; tile's projected corners, so the nearer tiles cover what they hide.
;
;   obj_tile    after a tile of the picture: its object, if it has one (part of draw_land)
;   obj_floor   the object under the craft lifts f_floor: flying into it is a crash
;
; Both run with $01 = $34: they call tri_face and read the window under the I/O.

OSLOT   = NCRAFT                ; screen points 0..8: the craft's slots, which draw_craft fills anew
        .cerror C_NVERT < 9, "an object needs nine screen points"

; ------------------------------------------------------------ which object
; ox, oz = the tile in the world (9 bits each), ohg = the height of its near left corner
; -> A = the object (3 * kind - 2 + size: 1 .. 12), Z set if there is none
onone   lda #0
        rts

obj_at  lda ox + 1              ; the block of 4 x 4 tiles: bx = x >> 2
        lsr a
        lda ox
        ror a
        lsr a
        tay
        lda noisetab,y
        sta otmp
        lda oz + 1
        lsr a
        lda oz
        ror a
        lsr a
        clc
        adc otmp
        tay
        lda noisetab,y          ; the block's hash
        sta oh
        and #OBJ_EMPTY
        cmp #OBJ_EMPTY
        beq onone
        lda ox                  ; one tile of the sixteen
        eor oh
        and #3
        bne onone
        lda oh
        lsr a
        lsr a
        eor oz
        and #3
        bne onone
        lda ohg                 ; not in the water
        beq onone
        ldx #NPADS - 1          ; nor near a pad
opad    sec
        lda ox
        sbc pad_xl,x
        tay
        lda ox + 1
        sbc pad_xh,x
        sta otmp
        tya
        clc
        adc #OBJ_PADCLEAR
        tay
        lda otmp
        adc #0
        and #1
        bne onext
        cpy #PADN + 2 * OBJ_PADCLEAR
        bcs onext
        sec
        lda oz
        sbc pad_zl,x
        tay
        lda oz + 1
        sbc pad_zh,x
        sta otmp
        tya
        clc
        adc #OBJ_PADCLEAR
        tay
        lda otmp
        adc #0
        and #1
        bne onext
        cpy #PADN + 2 * OBJ_PADCLEAR
        bcs onext
        jmp onone
onext   dex
        bpl opad
        ldx #0                  ; the ground's height picks the kinds
        lda ohg
        cmp #OBJ_BAND1
        bcc +
        ldx #4
        cmp #OBJ_BAND2
        bcc +
        ldx #8
+       stx otmp
        lda oh
        lsr a
        lsr a
        lsr a
        lsr a
        and #3
        clc
        adc otmp
        tax
        lda obj_kinds,x
        sta otmp
        lda oh                  ; its size: the hash's bits 6 and 7
        asl a
        rol a
        rol a
        and #3
        clc
        adc otmp
        rts

; ------------------------------------------------------------ the craft against it
obj_floor
        lda camtx               ; the tile under the craft and where in it
        sta ox
        lda f_xh
        sta ox + 1
        lda fz
        clc
        adc #C_SHIPREL
        tay
        and #31
        sta ofz
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc camtz
        sta oz
        lda f_zh
        adc #0
        and #1
        sta oz + 1
        lda oz
        and #15
        tax
        lda ox
        and #15
        clc
        adc maprowlo,x
        tax
        lda HWIN,x
        sta ohg
        jsr obj_at
        beq oout
        tax
        dex                     ; X = the kind - 1
        lda fx
        jsr oinside
        bcc oout
        lda ofz
        jsr oinside
        bcc oout
        lda f_floor
        clc
        adc obj_height,x
        sta f_floor
oout    rts

; carry set if margin <= A <= 32 - margin of kind X
oinside sta otmp
        cmp obj_marg,x
        bcc oout
        lda #32
        sec
        sbc obj_marg,x
        cmp otmp
        rts

; ------------------------------------------------------------ drawing
; The tile just drawn: column fl - rowbase[krow], row krow, hfl its near left height
obj_tile
        lda tramp               ; land only
        bne oout
        ldy krow
        cpy #OBJ_ROWS           ; none that far
        bcs oout
        lda fl
        sec
        sbc rowbase,y
        clc                     ; x = camtx - TILESX / 2 + column
        adc camtx
        tax
        lda f_xh
        adc #0
        sta ox + 1
        txa
        sec
        sbc #TILESX / 2
        sta ox
        bcs +
        dec ox + 1
+       tya
        clc
        adc camtz
        sta oz
        lda f_zh
        adc #0
        sta oz + 1
        lda hfl
        sta ohg
        jsr obj_at
        beq oout
        tax
        dex
        stx okind
        txa                     ; the kind's colours: six a kind
        asl a
        sta otmp
        asl a
        clc
        adc otmp
        sta ocol
        lda fogget + 1          ; the row's fog
        sta ofog + 1
        lda fogget + 2
        sta ofog + 2
        ldy krow
        lda rowr,y
        sta orf
        lda rowr + 1,y
        sta orb

        ; the footprint: each corner of the tile towards the opposite one by 1 / 2 ** shift
        ldx #3
ocorner stx oj
        lda fl
        clc
        adc ocoff,x
        tay                     ; Y = the corner
        txa
        eor #2
        tax
        lda fl
        clc
        adc ocoff,x
        sta oopp                ; the opposite one
        ldx oopp
        sec
        lda scrxlo,x
        sbc scrxlo,y
        sta od
        lda scrxhi,x
        sbc scrxhi,y
        jsr oshift
        ldx oj
        clc
        lda od
        adc scrxlo,y
        sta scrxlo + OSLOT,x
        lda od + 1
        adc scrxhi,y
        sta scrxhi + OSLOT,x
        ldx oopp
        sec
        lda scrylo,x
        sbc scrylo,y
        sta od
        lda scryhi,x
        sbc scryhi,y
        jsr oshift
        ldx oj
        clc
        lda od
        adc scrylo,y
        sta scrylo + OSLOT,x
        lda od + 1
        adc scryhi,y
        sta scryhi + OSLOT,x
        dex
        bpl ocorner

        ldx okind
        lda obj_wall,x
        bne owalls
        ldx #3                  ; a pyramid: the roof's faces on the footprint
        lda #0
        jmp oroof
owalls  ldy orf
        jsr oscale
        sta ohf
        ldx okind
        lda obj_wall,x
        ldy orb
        jsr oscale
        sta ohb
        ldx #3                  ; the walls' tops in slots 4 .. 7
-       lda scrxlo + OSLOT,x
        sta scrxlo + OSLOT + 4,x
        lda scrxhi + OSLOT,x
        sta scrxhi + OSLOT + 4,x
        ldy ohb
        cpx #0
        beq +
        cpx #3
        bne ++
+       ldy ohf
+       sty otmp
        sec
        lda scrylo + OSLOT,x
        sbc otmp
        sta scrylo + OSLOT + 4,x
        lda scryhi + OSLOT,x
        sbc #0
        sta scryhi + OSLOT + 4,x
        dex
        bpl -
        ldx #0                  ; front
        jsr oface
        lda krow                ; a far one shows only its front
        cmp #OBJ_FULL
        bcs ++
        lda scrxlo + OSLOT + 1  ; left if the back corner lies left of the front one
        cmp scrxlo + OSLOT
        lda scrxhi + OSLOT + 1
        sbc scrxhi + OSLOT
        bpl +
        ldx #1
        jsr oface
+       lda scrxlo + OSLOT + 3  ; right likewise
        cmp scrxlo + OSLOT + 2
        lda scrxhi + OSLOT + 3
        sbc scrxhi + OSLOT + 2
        bpl +
        ldx #2
        jsr oface
+       ldx #6                  ; the roof on the walls
        lda #4

oroof   stx oroofn              ; the first of the three roof faces in the table
        sta obase
        lda orf                 ; the apex above the middle of the base
        clc
        adc orb
        ror a
        tay
        ldx okind
        lda obj_roof,x
        jsr oscale
        sta ohf
        cmp #OBJ_TALL           ; bit 7 of ohalf: oturns takes half the differences
        ror a
        sta ohalf
        ldx obase
        clc
        lda scrxlo + OSLOT,x
        adc scrxlo + OSLOT + 2,x
        sta od
        lda scrxhi + OSLOT,x
        adc scrxhi + OSLOT + 2,x
        cmp #$80
        ror a
        sta scrxhi + OSLOT + 8
        lda od
        ror a
        sta scrxlo + OSLOT + 8
        clc
        lda scrylo + OSLOT,x
        adc scrylo + OSLOT + 2,x
        sta od
        lda scryhi + OSLOT,x
        adc scryhi + OSLOT + 2,x
        cmp #$80
        ror a
        sta od + 1
        ror od
        sec
        lda od
        sbc ohf
        sta scrylo + OSLOT + 8
        lda od + 1
        sbc #0
        sta scryhi + OSLOT + 8
        lda #3
        ldx krow
        cpx #OBJ_FULL
        bcc +
        lda #1
+       sta oleft
-       ldx oroofn
        jsr oturns
        beq +
        ldx oroofn
        jsr oface
+       inc oroofn
        dec oleft
        bne -
        rts

; od (low byte), A (high) -> od = that >> the kind's shift, keeps the sign
oshift  sta od + 1
        ldx okind
        lda obj_shift,x
        tax
        lda od + 1
-       cmp #$80
        ror a
        ror od
        dex
        bne -
        sta od + 1
        rts

; A * Y >> 7 -> A (a height in the world's units, 1/z of its row)
oscale  jsr umul
        asl prod
        lda prod + 1
        rol a
        rts

; draw face X of the table below
oface   lda oft0,x
        sta face_index
        lda oft1,x
        sta face_index + 1
        lda oft2,x
        sta face_index + 2
        lda oft3,x
        sta face_index + 3
        txa                     ; its colour: walls 0 .. 2, roof 3 .. 5 (both sets of slots)
        cmp #6
        bcc +
        sbc #3
+       clc
        adc ocol
        tax
        lda obj_col,x
        jsr ocolour
        jmp tri_face

; tpat = the colour A (ramp * 16 + level) in the fog that ofog points at
ocolour pha
        and #15
        tax
ofog    lda fogtab,x            ; (patched: the row's)
        sta otmp
        pla
        and #$f0
        ora otmp
        tax
        lda pidtab,x
        sta tpat
        rts

; A <> 0 if face X's first three points run clockwise on screen: (q - p) x (s - p) > 0, from the
; low bytes (every difference fits one)
oturns  ldy oft0,x
        sty oj
        lda oft1,x
        sta oopp                ; q
        lda oft2,x
        tax                     ; X = s
        ldy oj                  ; Y = p
        jsr odx
        sta od                  ; s.x - p.x
        jsr ody
        sta od + 1              ; s.y - p.y
        ldx oopp
        jsr odx                 ; q.x - p.x
        pha
        jsr ody
        sta ohb                 ; q.y - p.y
        pla
        ldy od + 1
        jsr smul
        lda prod
        sta ocross
        lda prod + 1
        sta ocross + 1
        lda ohb
        ldy od
        jsr smul
        sec
        lda ocross
        sbc prod
        sta ocross
        lda ocross + 1
        sbc prod + 1
        bmi +
        ora ocross
        rts
+       lda #0
        rts

; point X less point Y, halved for a tall object (the low byte then holds it), in x and in y
odx     sec
        lda scrxlo,x
        sbc scrxlo,y
        sta otmp
        lda scrxhi,x
        sbc scrxhi,y
        jmp ohalve
ody     sec
        lda scrylo,x
        sbc scrylo,y
        sta otmp
        lda scryhi,x
        sbc scryhi,y
ohalve  bit ohalf
        bpl +
        lsr a
        ror otmp
+       lda otmp
        rts

; the faces' points: walls front, left, right; the roof on the footprint; the roof on the walls
OF      = OSLOT
; after them the saucers' sixteen triangles (saucers.asm), whose points are the rim 0 .. 7, the top
; 8 and the bottom 9: the lower ones, the upper ones
OFACES  = 9
oft0    .byte OF + 4, OF + 5, OF + 7, OF + 0, OF + 1, OF + 3, OF + 4, OF + 5, OF + 7
        .fill 8, OF + 9
        .fill 8, OF + 8
oft1    .byte OF + 7, OF + 4, OF + 6, OF + 8, OF + 8, OF + 8, OF + 8, OF + 8, OF + 8
        .for k = 0, k < 8, k += 1
        .byte OF + k
        .next
        .for k = 0, k < 8, k += 1
        .byte OF + ((k + 1) & 7)
        .next
oft2    .byte OF + 3, OF + 0, OF + 2, OF + 3, OF + 0, OF + 2, OF + 7, OF + 4, OF + 6
        .for k = 0, k < 8, k += 1
        .byte OF + ((k + 1) & 7)
        .next
        .for k = 0, k < 8, k += 1
        .byte OF + k
        .next
oft3    .byte OF + 0, OF + 1, OF + 3, OF + 3, OF + 0, OF + 2, OF + 7, OF + 4, OF + 6
ocoff   .byte 0, TILESX + 1, TILESX + 2, 1      ; front left, back left, back right, front right

ox      .word 0                 ; the tile
oz      .word 0
ohg     .byte 0
oh      .byte 0
otmp    .byte 0
ofz     .byte 0
okind   .byte 0
ocol    .byte 0
orf     .byte 0                 ; 1/z of the tile's front and back row
orb     .byte 0
ohf     .byte 0
ohb     .byte 0
od      .word 0
oj      .byte 0
oopp    .byte 0
obase   .byte 0
oroofn  .byte 0
oleft   .byte 0
ocross  .word 0
ohalf   .byte 0
rowr    .fill TILESZ + 1, 0     ; 1/z of every row of corners (draw_land)
