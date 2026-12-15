; Shots (FLY=1): ref/lander_shots.py is the spec.
;
; shots_clear   new start: no shots
; shot_key      in fly_step: ORs the shot button into joyval bit 5
; shots_step    in fly_step, after the engine: move, count down, fire
; shots_view    after the camera height is known (fview): where each shot is on the screen
; shots_game    from mx_game, after the flip: one multiplexer entry for each shot in view
; shots_row     in draw_land, after each tile row: the shots in that row start to be covered
; shots_mark    from fill, for each polygon drawn after that: what it covers of the 4 x 4 pixels
; shots_cut     after the drawing: the back buffer's block of each shot in view, cut by the cover
;
; A shot is a world point: x, z in tiles 8.8 (as camx, camz), alt in world units 8.8,
; v in tiles / 256 per tick, life = ticks left (0 = free).

shots_clear
        lda #0
        ldx #S_NSHOT - 1
-       sta sh_life,x
        sta sv_on,x
        dex
        bpl -
        sta f_cool
        sta sk_n
        sta sk_on
        rts

; the button: RETURN, the fire button of a joystick in port 1, or (the test harness) joyinj bit 5
shot_key
        lda joyinj
        and #$20
        beq skey_on
.if !TEST
        lda #$fe                ; RETURN: row 0, column 1
        sta $dc00
        lda $dc01
        and #$02
        beq skey_on
        lda #$ff                ; no row selected: port B bit 4 is the fire button of port 1
        sta $dc00
        lda $dc01
        and #$10
        beq skey_on
.fi
        rts
skey_on   lda joyval
        ora #$20
        sta joyval
        rts

shots_step
        ldx #S_NSHOT - 1
ss_lp   lda sh_life,x
        beq ss_next
        dec sh_life,x
        beq ss_next
        clc
        lda sh_xl,x
        adc sh_vxl,x
        sta sh_xl,x
        lda sh_xh,x
        adc sh_vxh,x
        sta sh_xh,x
        clc
        lda sh_zl,x
        adc sh_vzl,x
        sta sh_zl,x
        lda sh_zh,x
        adc sh_vzh,x
        sta sh_zh,x
        stx sh_i
        jsr shot_ground
        ldx sh_i
        cmp sh_ah,x             ; the ground is as high as the shot: it is gone
        bcc ss_next
        lda #0
        sta sh_life,x
ss_next dex
        bpl ss_lp
        lda f_cool              ; the pause between two shots
        beq +
        dec f_cool
        bne ss_done
+       lda joyval
        and #$20
        beq ss_done
        lda f_mode
        cmp #CRASHED
        beq ss_done
        ldx #0                  ; the first free shot
-       lda sh_life,x
        beq ss_fire
        inx
        cpx #S_NSHOT
        bcc -
ss_done rts
ss_fire stx sh_i
        jsr craft_matrix        ; column 2: the nose
        ldx sh_i
        lda camx
        sta sh_xl,x
        lda camx+1
        sta sh_xh,x
        clc
        lda camz
        adc #<S_SHIPREL8
        sta sh_zl,x
        lda camz+1
        adc #>S_SHIPREL8
        sta sh_zh,x
        lda f_alt
        sta sh_al,x
        lda f_alt+1
        sec
        sbc #S_DROP
        sta sh_ah,x
        lda m_x2                ; v = nose >> 1, signed
        jsr shot_half
        sta sh_vxl,x
        tya
        sta sh_vxh,x
        lda m_z2
        jsr shot_half
        sta sh_vzl,x
        tya
        sta sh_vzh,x
        lda #S_LIFE
        sta sh_life,x
        lda #S_COOL
        sta f_cool
        rts

; A = A >> 1 (arithmetic), Y = its sign byte
shot_half
        ldy #0
        cmp #$80
        bcc +
        dey
+       cmp #$80
        ror a
        rts

; X = shot -> A = height of the ground at it (ground() from the point where it has the tile)
shot_ground
        lda sh_xh,x
        and #MAPMASK
        sta c_gix
        lda sh_xl,x
        lsr a
        lsr a
        lsr a
        sta c_gfx
        lda sh_zh,x
        and #MAPMASK
        sta c_giz
        lda sh_zl,x
        lsr a
        lsr a
        lsr a
        sta c_gt
        jmp ground_go

; The picture of each shot: sv_on = 1 and its sprite position sv_xl/sv_xh/sv_y, or sv_on = 0.
; relx, relz = the world distance from the camera >> 3 (world units); r = 1/z at depth ZNEAR +
; relz; x = CX + relx * r >> 8; y = CY + (camera height - alt) * r >> 8 (as the craft is projected)
shots_view
        lda #0
        sta sk_n
        sta sk_on
        ldx #S_NSHOT * 5 - 1
-       sta sk_act,x            ; sk_act and sk_cov follow each other: 4 + 16 bytes
        dex
        bpl -
        ldx #S_NSHOT - 1
sv_lp   lda #0
        sta sv_on,x
        lda sh_life,x
        bne +
        jmp sv_next
+       sec                     ; relz
        lda sh_zl,x
        sbc camz
        sta sv_t
        lda sh_zh,x
        sbc camz+1
        .rept 3
        cmp #$80
        ror a
        ror sv_t
        .endrept
        sta sv_zh
        lda sv_zh
        bmi sv_nx             ; behind the nearest row
        lda sv_t                ; depth = ZNEAR + relz must stay below 768 (the 1/z tables)
        clc
        adc #ZNEAR
        tay
        lda sv_zh
        adc #0
        beq sv_r0
        cmp #1
        beq sv_r1
        cmp #3
        bcs sv_nx
        lda recipz2,y
        jmp sv_rr
sv_r0   lda recipz0,y
        jmp sv_rr
sv_r1   lda recipz1,y
sv_rr   sta sv_r
        lda camz                ; tile row = (relz + (camz & 255) >> 3) >> 5, 0 = the nearest
        lsr a
        lsr a
        lsr a
        clc
        adc sv_t
        sta sv_rl
        lda sv_zh
        adc #0
        asl a
        asl a
        asl a
        sta sv_rh
        lda sv_rl
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        ora sv_rh
        sta sv_row
        jmp sv_go
sv_nx   jmp sv_next
sv_go
        sec                     ; relx
        lda sh_xl,x
        sbc camx
        sta sv_t
        lda sh_xh,x
        sbc camx+1
        .rept 3
        cmp #$80
        ror a
        ror sv_t
        .endrept
        sta sv_zh               ; sign and high byte
        lda sv_zh
        bpl +
        lda #0                  ; |relx|
        sec
        sbc sv_t
        sta sv_t
        lda #0
        sbc sv_zh
        sta sv_zh
+       lda sv_t                ; |relx| * r >> 8 = hi * r + (lo * r >> 8)
        ldy sv_r
        jsr umul
        lda prod+1
        sta sv_t
        lda sv_zh
        ldy sv_r
        jsr umul
        lda prod
        clc
        adc sv_t
        sta sv_m
        lda prod+1
        adc #0
        bne sv_ny             ; far outside the screen
        lda sh_xl,x             ; the sign of relx again
        sec
        sbc camx
        lda sh_xh,x
        sbc camx+1
        bmi sv_left
        lda #SCR_CX
        clc
        adc sv_m
        bcs sv_ny
        cmp #160
        bcs sv_ny
        jmp sv_x
sv_left lda #SCR_CX
        sec
        sbc sv_m
        bcc sv_ny
        jmp sv_x2
sv_ny   jmp sv_next
sv_x2
sv_x    sta sv_sx
        lda c_camh              ; camera height - alt
        sec
        sbc sh_ah,x
        bcc sv_next
        beq sv_next
        ldy sv_r
        jsr umul
        lda prod+1              ; y = CY + that: it must be in 0 .. 79
.if SCR_CY < 0
        sec
        sbc #-SCR_CY
        bcc sv_next
.else
        clc
        adc #SCR_CY
        bcs sv_next
.fi
        cmp #80
        bcs sv_next
        sta sv_sy,x
        lda sv_sx
        sta sv_sxa,x
        lda sv_row
        sta sv_rowa,x
        inc sk_n
        lda sv_sy,x
        asl a                   ; sprite y = 2 * y + 50 - CELLY
        clc
        adc #S_YOFF
        sta sv_y,x
        lda sv_sx               ; sprite x = 24 + 2 * (x - CELLX)
        asl a
        sta sv_xl,x
        lda #0
        rol a
        sta sv_xh,x
        lda sv_xl,x
        clc
        adc #S_XOFF
        sta sv_xl,x
        bcc +
        inc sv_xh,x
+       lda #1
        sta sv_on,x
sv_next dex
        bmi +
        jmp sv_lp
+       rts

; after tile row krow of the picture: the shots in that row start to be covered
shots_row
        lda sk_n
        beq skr_out
        ldx #S_NSHOT - 1
skr_lp   lda sv_on,x
        beq skr_nx
        lda sv_rowa,x
        cmp krow
        bne skr_nx
        lda #1
        sta sk_act,x
        sta sk_on
skr_nx   dex
        bpl skr_lp
skr_out  rts

; A polygon was filled: rows ymin .. ymax - 1, pixels left[y] .. right[y] - 1. For each shot that is
; covering: its 4 x 4 pixels are columns sx - 2 .. sx + 1 of rows sy - 2 .. sy + 1, a nibble a row
; (the first column in bit 3), sk_cov[4 * shot + row]
shots_mark
        ldx #S_NSHOT - 1
skm_lp   lda sk_act,x
        beq skm_nx
        jsr skm_one
skm_nx   dex
        bpl skm_lp
        rts

; shot X: the window rows hi = ymax + 2 - sy (exclusive) and lo = ymin + 2 - sy, clamped to 0 .. 4
skm_one lda ymax
        clc
        adc #2
        sec
        sbc sv_sy,x
        bcc skm_r1
        bne +
skm_r1  rts
+       cmp #5
        bcc +
        lda #4
+       sta skm_hi
        lda ymin
        clc
        adc #2
        sec
        sbc sv_sy,x
        bcs +
        lda #0
+       cmp skm_hi
        bcc +
        rts
+       sta skm_w
skm_row lda sv_sy,x             ; the bitmap row y = sy - 2 + w
        clc
        adc skm_w
        sec
        sbc #2
        tay
        lda left,y              ; the first window column covered: left + 2 - sx
        clc
        adc #2
        sec
        sbc sv_sxa,x
        bcs +
        lda #0
+       cmp #4
        bcs skm_rn
        sta skm_a
        lda right,y             ; the column after the last: right + 2 - sx
        clc
        adc #2
        sec
        sbc sv_sxa,x
        bcc skm_rn
        cmp #5
        bcc +
        lda #4
+       tay
        lda skm_first,y
        ldy skm_a
        and skm_rest,y          ; the first b pixels, but not the first a
        beq skm_rn
        sta skm_m
        txa
        asl a
        asl a
        clc
        adc skm_w
        stx skm_x
        tax
        lda skm_m
        ora sk_cov,x
        sta sk_cov,x
        ldx skm_x
skm_rn  inc skm_w
        lda skm_w
        cmp skm_hi
        bcc skm_row
skm_ret rts

; the blocks of the shots in view in the back buffer: the shape (6 lines, byte 1 of each) cut by the cover
shots_cut
        lda sk_n
        beq skc_out
        lda backhi
        and #$80
        ora #$40
        sta skc_bank
        ldx #S_NSHOT - 1
skc_lp   lda sv_on,x
        beq skc_nx
        lda skc_lo,x
        sta skc_st + 1
        lda skc_hi,x
        ora skc_bank
        sta skc_st + 2
        txa
        asl a
        asl a
        sta skc_b
        stx skc_x
        ldy #5
skc_r    lda skc_nib,y
        clc
        adc skc_b
        tax
        lda sk_cov,x
        tax
        lda ckeep,x
        and skc_base,y
        ldx skc_off,y
skc_st   sta $ff00,x
        dey
        bpl skc_r
        ldx skc_x
skc_nx   dex
        bpl skc_lp
skc_out  rts

skm_first .byte 0, 8, 12, 14, 15         ; the first n columns of a window row (the first in bit 3)
skm_rest  .byte 15, 7, 3, 1              ; all but the first n
skc_lo    .for i = 0, i < S_NSHOT, i += 1
         .byte <((S_PTR + i) * 64)
         .next
skc_hi    .for i = 0, i < S_NSHOT, i += 1
         .byte >((S_PTR + i) * 64)
         .next
skc_nib   .byte 0, 1, 1, 2, 2, 3         ; shape line -> window row
skc_off   .byte 1, 4, 7, 10, 13, 16      ; byte 1 of the line
skc_base  .byte $14, $69, $69, $69, $69, $14     ; cells 4 .. 7 of the shot's lines 0 .. 5 (S_PTR's shape)

.if !TEST
; the entries of the shots in view
shots_game
        ldy #0
sg_lp   lda sv_on,y
        beq sg_next
        jsr mx_new
        bcs sg_next
        lda sv_xl,y
        sta vs_xlo,x
        lda sv_xh,y
        sta vs_xhi,x
        lda sv_y,y
        sta vs_y,x
        tya
        clc
        adc #S_PTR              ; each shot has its own block: it is cut differently
        sta vs_ptr,x
        lda #S_COL
        sta vs_col,x
        lda #$ff
        sta vs_hw,x
sg_next iny
        cpy #S_NSHOT
        bcc sg_lp
        rts
.fi

