; Flying the craft (FLY=1): thrust, gravity, drag, the ground, landing on the pad and
; crashing. ref/lander_fly.py is the spec.
;
; fly_start    once, and after a crash
; fly_step     in draw_land instead of camera_move
; fly_contact  from craft_setup: ground, landing or crash, camera height, the view
;              of the craft
; craft_show   after the flip: sprite height and colours of the frame now shown

FLYING  = 0
LANDED  = 1
CRASHED = 2
TM_PAD  = 2                     ; class of a pad tile in TMAP

fly_start
        lda #<F_STARTX
        sta camx
        lda #>F_STARTX
        sta camx+1
        lda #<F_STARTZ
        sta camz
        lda #>F_STARTZ
        sta camz+1
        lda #<F_STARTALT
        sta f_alt
        lda #>F_STARTALT
        sta f_alt+1
        ldx #5
        lda #0
-       sta f_vel,x
        dex
        bpl -
        sta f_xfrac
        sta f_zfrac
        sta f_timer
        sta c_yaw
        sta c_tilt
        lda #LANDED
        sta f_mode
        rts

fly_step
        lda #$ff                ; port A all high: the joystick pulls lines low
        sta $dc00
        lda $dc00
        and joyinj
        eor #$ff
        sta joyval              ; bit 0 up, 1 down, 2 left, 3 right, 4 fire
        lda f_mode
        cmp #CRASHED
        bne falive
        dec f_timer
        bne +
        jmp fly_start           ; try again from the pad
+       lda c_yaw               ; tumble
        clc
        adc #16
        sta c_yaw
        rts
falive  jsr craft_steer
        lda f_mode              ; sideways thrust: always in the air, on the ground only with fire
        beq fsidethrust         ; FLYING
        lda joyval
        and #16
        beq fnothrust
fsidethrust
        jsr craft_matrix        ; column 1 is the craft's "down"
        lda m_x1
        jsr fside
        ldx #f_vx - f_vel
        jsr fadd
        lda m_z1
        jsr fside
        ldx #f_vz - f_vel
        jsr fadd
        lda joyval              ; fire: up
        and #16
        beq fnothrust
        lda #F_UP
        ldx #f_vy - f_vel
        jsr fadd
fnothrust
        lda f_vy
        sec
        sbc #F_GRAVITY
        sta f_vy
        bcs +
        dec f_vy+1
+       ldx #4                  ; drag on vx, vz, vy: v -= v >> 6
fdrag   lda f_vel,x
        sta c_tmp
        lda f_vel+1,x
        asl c_tmp
        rol a
        asl c_tmp
        rol a
        sta c_tmp               ; v >> 6 fits a signed byte, |v| < 8192
        ldy #0
        cmp #$80
        bcc +
        dey
+       sty c_tmp+1
        lda f_vel,x
        sec
        sbc c_tmp
        sta f_vel,x
        lda f_vel+1,x
        sbc c_tmp+1
        sta f_vel+1,x
        dex
        dex
        bpl fdrag
        ; position, 24 bits: fraction, camx / camz
        clc
        lda f_xfrac
        adc f_vx
        sta f_xfrac
        lda camx
        adc f_vx+1
        sta camx
        ldy #0
        lda f_vx+1
        bpl +
        dey
+       tya
        adc camx+1
        sta camx+1
        clc
        lda f_zfrac
        adc f_vz
        sta f_zfrac
        lda camz
        adc f_vz+1
        sta camz
        ldy #0
        lda f_vz+1
        bpl +
        dey
+       tya
        adc camz+1
        sta camz+1
        clc
        lda f_alt
        adc f_vy
        sta f_alt
        lda f_alt+1
        adc f_vy+1
        sta f_alt+1
        cmp #F_ALTMAX
        bcc +
        lda #F_ALTMAX
        sta f_alt+1
        lda #0
        sta f_alt
        sta f_vy
        sta f_vy+1
+       rts

; matrix element A -> floor(-A * F_SIDE / 64) as a signed byte
fside   eor #$ff
        clc
        adc #1
        sta c_tmp
        bpl +
        eor #$ff
        clc
        adc #1
+       ldy #F_SIDE
        jsr umul
        bit c_tmp
        bpl +
        lda #0
        sec
        sbc prod
        sta prod
        lda #0
        sbc prod+1
        sta prod+1
+       asl prod
        rol prod+1
        asl prod
        rol prod+1
        lda prod+1
        rts

; velocity at f_vel + X += signed byte A
fadd    ldy #0
        cmp #$80
        bcc +
        dey
+       clc
        adc f_vel,x
        sta f_vel,x
        tya
        adc f_vel+1,x
        sta f_vel+1,x
        rts

fly_contact
        lda fz                  ; ground under the craft
        clc
        adc #C_SHIPREL
        tay
        lda fx
        clc
        adc #64
        jsr ground
        clc
        adc #F_GEAR
        sta f_floor
        lda f_mode
        cmp #CRASHED
        beq fsit
        lda f_alt+1             ; touching: alt <= floor * 256
        cmp f_floor
        bcc ftouch
        bne fabove
        lda f_alt
        beq ftouch
fabove  lda #FLYING
        sta f_mode
        jmp fview
ftouch  lda f_mode
        bne fsit                ; landed stays landed
        lda f_vy                ; soft enough: vy >= -F_LANDVY ...
        clc
        adc #<F_LANDVY
        lda f_vy+1
        adc #>F_LANDVY
        bmi fcrash
        ldx #f_vx - f_vel       ; ... |vx|, |vz| <= F_LANDVH ...
        jsr fslow
        bcs fcrash
        ldx #f_vz - f_vel
        jsr fslow
        bcs fcrash
        lda c_tilt              ; ... upright ...
        cmp #F_LANDTILT + 1
        bcs fcrash
        lda c_giz               ; ... and over the pad (ground() left the tile)
        sec
        sbc #1
        and #MAPMASK
        tax
        lda maprowlo,x
        sta c_gptr
        lda maprowhi,x
        clc
        adc #>TMAP
        sta c_gptr+1
        ldy c_gix
        lda (c_gptr),y
        lsr a
        lsr a
        lsr a
        lsr a
        cmp #TM_PAD
        bne fcrash
        lda #LANDED
        sta f_mode
        bne fsit
fcrash  lda #CRASHED
        sta f_mode
        lda #F_CRASH
        sta f_timer
fsit    lda f_floor             ; on the ground, at rest
        sta f_alt+1
        ldx #5
        lda #0
        sta f_alt
-       sta f_vel,x
        dex
        bpl -
fview   lda f_alt+1             ; camera: follows the craft, not below F_CAMFLOOR
        clc
        adc #C_BELOW
        cmp #F_CAMFLOOR
        bcs +
        lda #F_CAMFLOOR
+       sta c_camh
        sec
        sbc f_alt+1
        sta f_below
        cmp #C_RBMAX            ; the picture's view angle stops at C_RBMAX
        bcc +
        lda #C_RBMAX
+       asl a
        sta c_rb2
        ldy #C_RECIP0
        jsr umul
        lda prod+1
        sec
        sbc #C_CVY
        sta c_voff
        lda f_below             ; sprite height: the craft moves down near the ground
        ldy #C_RECIP0
        jsr umul
        asl prod
        rol prod+1
        lda prod+1
        clc
        adc #50 + 2 * SCR_CY - C_CVY
        sta c_spry
        rts

; carry set if |velocity at f_vel + X| > F_LANDVH
fslow   lda f_vel,x
        clc
        adc #<F_LANDVH
        tay
        lda f_vel+1,x
        adc #>F_LANDVH          ; 0 .. 2 * F_LANDVH if slow enough (negative wraps high)
        cmp #>(2 * F_LANDVH)
        bne +
        cpy #<(2 * F_LANDVH + 1)
+       rts

.if !TEST
craft_show
        lda c_spry
        sta $d001
        sta $d003
        clc
        adc #21
        sta $d005
        sta $d007
        ldx #0                  ; colours: normal, or flashing after a crash
        lda f_mode
        cmp #CRASHED
        bne +
        ldx #3
        lda f_timer
        and #4
        beq +
        ldx #6
+       lda fcolours,x
        sta $d025
        lda fcolours+1,x
        sta $d026
        lda fcolours+2,x
        ldx #3
-       sta $d027,x
        dex
        bpl -
        rts

;       $d025, $d026, sprite colour
fcolours
        .byte C_WHITE, C_DGREY, C_LGREY
        .byte 7, 2, 8           ; yellow, red, orange
        .byte 2, 0, 7
.fi

f_vel                           ; vx, vz, vy: 16 bit signed each
f_vx    .word 0
f_vz    .word 0
f_vy    .word 0
f_alt   .word 0
f_xfrac .byte 0
f_zfrac .byte 0
f_mode  .byte 0
f_timer .byte 0
f_floor .byte 0
f_below .byte 0
