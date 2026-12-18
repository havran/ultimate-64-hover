; The shots of the guns (spec: shot_steps() and shot_dots() in mega/ref_land.py); the buttons that
; fire them and the barrels on the model are in guns.asm.
;
;   shots_clear   a new start: none in the air
;   shots_step    one tick of the world ($01 = $34), after the craft and the camera have moved
;   shots_project before the picture's rows ($01 = $34)
;   shots_row     after the tiles of row krow ($01 = $34)
;
; A shot is a point of the world: x, z in tiles 8.8 and the height in units 8.8, with a velocity a
; tick. It goes where the nose points, with the craft's own speed over the ground.

shots_clear
        lda #0
        sta sh_cool
        ldx #SHOT_N - 1
-       sta sh_life,x
        sta sd_a,x              ; and the saucers shot down are back
        sta sd_b,x
        dex
        bpl -
        rts

; c_tmp + 1 : c_tmp = (\1 - \2) >> 3, signed
rel8    .macro
        lda \1,x
        sec
        sbc \2
        sta c_tmp
        lda \3,x
        sbc \2 + 1
        .rept 3
        cmp #$80
        ror a
        ror c_tmp
        .endrept
        sta c_tmp + 1
        .endm

shots_step
        ldx #SHOT_N - 1
gmove   lda sh_life,x
        bne +
        jmp gnext
+       dec sh_life,x
        bne +
        jmp gnext
+       ldy #0
        lda sh_vx,x
        bpl +
        dey
+       clc
        adc sh_xl,x
        sta sh_xl,x
        tya
        adc sh_xh,x
        sta sh_xh,x
        ldy #0
        lda sh_vz,x
        bpl +
        dey
+       clc
        adc sh_zl,x
        sta sh_zl,x
        tya
        adc sh_zh,x
        sta sh_zh,x
        lda sh_al,x
        clc
        adc sh_vyl,x
        sta sh_al,x
        lda sh_ah,x
        adc sh_vyh,x
        sta sh_ah,x
        ; still over the tiles drawn? -HALFW <= (x - camx) >> 3 < HALFW
        .cerror (SHOT_HALFW * 8) & 255 != 0, "the test of the columns takes whole pages"
        lda sh_xl,x
        sec
        sbc camx
        lda sh_xh,x
        sbc camx + 1
        clc
        adc #>(SHOT_HALFW * 8)
        cmp #>(SHOT_HALFW * 16)
        bcs gkill
        ; 0 <= ((z - camz) >> 3) + fz < TILESZ * TILE
        .cerror >(TILESZ * TILE) != 1, "the test of the rows takes one page and a part"
        #rel8 sh_zl, camz, sh_zh
        lda c_tmp
        clc
        adc fz
        sta c_tmp
        lda c_tmp + 1
        adc #0
        beq +
        cmp #1
        bne gkill
        lda c_tmp
        cmp #<(TILESZ * TILE)
        bcs gkill
+       stx sh_i                        ; the ground under it, between the four corners
        lda sh_xh,x
        and #MAPMASK
        sta c_gix
        lda sh_zh,x
        and #MAPMASK
        sta c_giz
        lda sh_xl,x
        lsr a
        lsr a
        lsr a
        sta c_gfx
        lda sh_zl,x
        lsr a
        lsr a
        lsr a
        sta c_gt
        jsr ground_go
        ldx sh_i
        cmp sh_ah,x
        bcs gkill
        jmp sc_shot                     ; (a saucer in the way) and on to gnext
gkill   lda #0
        sta sh_life,x
gnext   dex
        bmi +
        jmp gmove
+
        lda sh_cool                     ; a volley every SHOT_COOL ticks
        beq +
        dec sh_cool
        bne gdone
+       lda joyval
        and #32
        beq gdone
        lda f_mode
        cmp #CRASHED
        beq gdone
        jsr craft_matrix
        ldx #C_NVERT - 3                ; the left barrel's tip, then the right one's
        jsr craft_point
        ldy #C_NVERT - 3
        jsr gfire
        ldx #C_NVERT - 1
        jsr craft_point
        ldy #C_NVERT - 1
        ; a shot from the model's point Y, into the first free slot
gfire   ldx #0
-       lda sh_life,x
        beq +
        inx
        cpx #SHOT_N
        bne -
gdone   rts
+       lda #SHOT_LIFE
        sta sh_life,x
        lda #SHOT_COOL
        sta sh_cool
        lda c_rx,y                      ; x = camx + 4 rx
        jsr times4
        clc
        adc camx
        sta sh_xl,x
        lda c_tmp
        adc camx + 1
        sta sh_xh,x
        lda c_rz,y                      ; z = camz + 8 SHIPREL + 4 rz
        jsr times4
        clc
        adc #<(C_SHIPREL * 8)
        sta sh_zl,x
        lda c_tmp
        adc #>(C_SHIPREL * 8)
        sta sh_zh,x
        lda sh_zl,x
        clc
        adc camz
        sta sh_zl,x
        lda sh_zh,x
        adc camz + 1
        sta sh_zh,x
        lda c_ry,y                      ; alt = the craft's - 128 ry (y is down)
        cmp #$80
        ror a                           ; ry >> 1, the odd bit in the carry
        sta c_tmp
        lda #0
        ror a
        sta c_tmp + 1
        lda f_alt
        sec
        sbc c_tmp + 1
        sta sh_al,x
        lda f_alt + 1
        sbc c_tmp
        sta sh_ah,x
        ldy #f_vx - f_vel               ; vx = nose >> 1, with the craft's speed
        lda m_x2
        jsr speed
        sta sh_vx,x
        ldy #f_vz - f_vel
        lda m_z2
        jsr speed
        sta sh_vz,x
        lda #0                          ; vy = -16 ny (a height goes up, y goes down)
        sta c_tmp
        lda m_y2
        bpl +
        dec c_tmp
+       .rept 4
        asl a
        rol c_tmp
        .endrept
        sta c_tmp + 1
        lda #0
        sec
        sbc c_tmp + 1
        sta sh_vyl,x
        lda #0
        sbc c_tmp
        sta sh_vyh,x
        rts

; A signed -> c_tmp : A = 4 A
times4  sta c_tmp + 1
        lda #0
        sta c_tmp
        lda c_tmp + 1
        bpl +
        dec c_tmp
+       asl a
        rol c_tmp
        asl a
        rol c_tmp
        rts

; A = the nose's part, Y = the velocity: (A >> 1) + (7 v >> 8). Keeps X.
speed   cmp #$80
        ror a
        sta sh_i
        lda f_vel,y                     ; 7 v = 8 v - v
        sta c_tmp
        lda f_vel + 1,y
        .rept 3
        asl c_tmp
        rol a
        .endrept
        sta c_tmp + 1
        lda c_tmp
        sec
        sbc f_vel,y
        lda c_tmp + 1
        sbc f_vel + 1,y
        clc
        adc sh_i
        rts

; where the shots are in this picture: the row of tiles (255: not in sight), the byte, the line
shots_project
        ldx #SHOT_N - 1
gproj   stx sh_i
        lda #255
        sta sh_row,x
        lda sh_life,x
        bne +
        jmp gpnext
+
        #rel8 sh_zl, camz, sh_zh        ; its row of tiles, and r = 1/z there
        lda c_tmp
        clc
        adc fz
        sta sh_t
        lda c_tmp + 1
        adc #0
        asl sh_t                        ; t >> 5 (t < 512)
        rol a
        asl sh_t
        rol a
        asl sh_t
        rol a
        sta sh_t
        lda c_tmp
        clc
        adc #<ZNEAR
        tay
        lda c_tmp + 1
        adc #>ZNEAR
        clc
        adc #>recipz
        sta gprz + 2
gprz    lda recipz,y                    ; (page patched)
        sta sh_r
        #rel8 sh_xl, camx, sh_xh        ; x = CX +- (|relx| * r >> 7)
        lda c_tmp + 1
        sta sh_sign
        bpl +
        lda #0
        sec
        sbc c_tmp
        sta c_tmp
+       lda c_tmp
        ldy sh_r
        jsr umul
        asl prod
        rol prod + 1
        lda #0
        rol a
        sta c_tmp + 1                   ; off = c_tmp + 1 : prod + 1
        lda sh_sign
        bmi +
        lda #<SCR_CX
        clc
        adc prod + 1
        sta c_tmp
        lda #>SCR_CX
        adc c_tmp + 1
        jmp ++
+       lda #<SCR_CX
        sec
        sbc prod + 1
        sta c_tmp
        lda #>SCR_CX
        sbc c_tmp + 1
+       ldx sh_i
        cmp #0                          ; 0 <= x <= 318
        beq +
        cmp #1
        bne gpnext
        lda c_tmp
        cmp #<319
        bcs gpnext
        sec                             ; (the byte of x >= 256)
        bcs ++
+       clc
+       lda c_tmp
        ror a                           ; the byte; the carry: an odd pixel, so both ends are odd
        sta sh_bx,x
        lda pidtab + SH_WHITE
        bcc +
        ora #$c0
+       sta sh_pat,x
        lda c_camh                      ; y = CY + ((camh - h) * r >> 7)
        sec
        sbc sh_ah,x
        beq gpnext
        bcc gpnext
        ldy sh_r
        jsr umul
        asl prod
        rol prod + 1
        bcs gpnext
        lda prod + 1
        clc
        adc #SCR_CY
        bcs gpnext
        cmp #CLIPTOP
        bcc gpnext
        cmp #CLIPBOT - 1
        bcs gpnext
        sta sh_sy,x
        lda sh_t
        sta sh_row,x
gpnext  ldx sh_i
        dex
        bmi +
        jmp gproj
+       rts

; the dots of row krow: two lines of two pixels
shots_row
        ldx #SHOT_N - 1
grow_    lda sh_row,x
        cmp krow
        bne +
        ldy sh_sy,x
        jsr gdot
        ldy sh_sy,x
        iny
        jsr gdot
+       dex
        bpl grow_
        rts

gdot    lda cnt,y                       ; a span into line Y, if its list has room
        beq +
        cmp #PL_ROOMCNT
        bcs +
        sty sh_i
        tya
        clc
        adc #BUF
        sta p0 + 1
        lda #0
        sta p0
        lda cnt,y
        tay
        lda sh_bx,x
        sta (p0),y
        iny
        clc
        adc #1
        sta (p0),y
        iny
        lda sh_pat,x
        sta (p0),y
        iny
        tya
        ldy sh_i
        sta cnt,y
+       rts

; ------------------------------------------------------------ data
; the craft's points after the rotation (craft_math.asm)
c_rx    .fill C_NALL, 0
c_ry    .fill C_NALL, 0
c_rz    .fill C_NALL, 0

sh_life .fill SHOT_N, 0                 ; ticks left, 0: free
sh_xl   .fill SHOT_N + 1, 0            ; (one more: the craft's, for saucer_hit.asm)
sh_xh   .fill SHOT_N + 1, 0
sh_zl   .fill SHOT_N + 1, 0
sh_zh   .fill SHOT_N + 1, 0
sh_al   .fill SHOT_N, 0
sh_ah   .fill SHOT_N + 1, 0
sh_vx   .fill SHOT_N, 0
sh_vz   .fill SHOT_N, 0
sh_vyl  .fill SHOT_N, 0
sh_vyh  .fill SHOT_N, 0
sh_row  .fill SHOT_N, 0                 ; of the picture: shots_project
sh_bx   .fill SHOT_N, 0
sh_pat  .fill SHOT_N, 0
sh_sy   .fill SHOT_N, 0
sh_cool .byte 0
sh_i    .byte 0
sh_t    .byte 0
sh_r    .byte 0
sh_sign .byte 0
