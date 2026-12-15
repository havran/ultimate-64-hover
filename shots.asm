; Shots (FLY=1): ref/lander_shots.py is the spec.
;
; shots_clear   new start: no shots
; shot_key      in fly_step: ORs the shot button into joyval bit 5
; shots_step    in fly_step, after the engine: move, count down, fire
; shots_view    after the camera height is known (fview): where each shot is on the screen
; shots_game    from mx_game, after the flip: one multiplexer entry for each shot in view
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
        rts

; the button: RETURN, the fire button of a joystick in port 1, or (the test harness) joyinj bit 5
shot_key
        lda joyinj
        and #$20
        beq sk_on
.if !TEST
        lda #$fe                ; RETURN: row 0, column 1
        sta $dc00
        lda $dc01
        and #$02
        beq sk_on
        lda #$ff                ; no row selected: port B bit 4 is the fire button of port 1
        sta $dc00
        lda $dc01
        and #$10
        beq sk_on
.fi
        rts
sk_on   lda joyval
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
        lda #S_PTR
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

f_cool  .byte 0                 ; ticks until the next shot is allowed
sh_i    .byte 0
sv_t    .byte 0
sv_zh   .byte 0
sv_r    .byte 0
sv_m    .byte 0
sv_sx   .byte 0
sh_xl   .fill S_NSHOT, 0
sh_xh   .fill S_NSHOT, 0
sh_zl   .fill S_NSHOT, 0
sh_zh   .fill S_NSHOT, 0
sh_al   .fill S_NSHOT, 0
sh_ah   .fill S_NSHOT, 0
sh_vxl  .fill S_NSHOT, 0
sh_vxh  .fill S_NSHOT, 0
sh_vzl  .fill S_NSHOT, 0
sh_vzh  .fill S_NSHOT, 0
sh_life .fill S_NSHOT, 0
sv_on   .fill S_NSHOT, 0
sv_xl   .fill S_NSHOT, 0
sv_xh   .fill S_NSHOT, 0
sv_y    .fill S_NSHOT, 0
