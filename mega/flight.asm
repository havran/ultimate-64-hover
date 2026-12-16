; Flying the craft in land.asm: thrust, gravity, drag, the ground, landing on the pad, crashing and
; fuel. The physics is the lander's (../fly.asm) without the objects, shots, exhaust and score.
; Spec: tick() in mega/ref_land.py (which uses ref/lander_fly.py).
;
;   fly_start   once, and after a crash
;   step        one video frame: the joystick, the craft's motion, the ground, the camera
;   fuel_line   the fuel left, a line at the top left, into the picture

; position (24 bits: fraction \2, \3) += 7 * velocity \1
fmove   .macro
        lda \1
        sta c_tmp
        lda \1 + 1
        sta c_tmp + 1
        .for i = 0, i < 3, i += 1
        asl c_tmp
        rol c_tmp + 1
        .next
        sec                     ; 8 v - v
        lda c_tmp
        sbc \1
        sta c_tmp
        lda c_tmp + 1
        sbc \1 + 1
        sta c_tmp + 1
        clc
        lda \2
        adc c_tmp
        sta \2
        lda \3
        adc c_tmp + 1
        sta \3
        ldy #0
        lda c_tmp + 1
        bpl +
        dey
+       tya
        adc \3 + 1
        sta \3 + 1
        .endm

FLYING  = 0
LANDED  = 1
CRASHED = 2

fly_start
        lda #<F_STARTX
        sta camx
        lda #>F_STARTX
        sta camx + 1
        lda #<F_STARTZ
        sta camz
        lda #>F_STARTZ
        sta camz + 1
        lda #<F_STARTALT
        sta f_alt
        lda #>F_STARTALT
        sta f_alt + 1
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
        lda #<F_FUELMAX
        sta f_fuel
        lda #>F_FUELMAX
        sta f_fuel + 1
        lda #LANDED
        sta f_mode
        rts

step    lda #$ff                ; port A all high: the joystick pulls lines low
        sta $dc00
        lda $dc00
        and joyinj
        eor #$ff
        and #$1f
        sta joyval              ; bit 0 up, 1 down, 2 left, 3 right, 4 fire
        lda f_mode
        cmp #CRASHED
        bne falive
        dec f_timer
        bne +
        jsr fly_start           ; try again from the pad, with a full tank
        jmp ftail
+       lda c_yaw               ; tumble
        clc
        adc #16
        sta c_yaw
        jmp ftail
falive  jsr craft_steer
        lda f_fuel              ; an empty tank: no thrust at all
        ora f_fuel + 1
        bne fpower
        jmp fnothrust
fpower  lda f_mode              ; sideways thrust: always in the air, on the ground only with fire
        beq fsidethrust         ; FLYING
        lda joyval
        and #16
        bne fsidethrust
        jmp fnothrust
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
        lda joyval              ; the stick pushes: fuel
        and #15
        beq fnostick
        lda #F_SIDEBURN
        jsr fuel_sub
fnostick
        lda joyval              ; fire: up
        and #16
        beq fnothrust
        lda #F_UP
        ldx #f_vy - f_vel
        jsr fadd
        lda #F_BURN
        jsr fuel_sub
fnothrust
        lda f_vy
        sec
        sbc #F_GRAVITY
        sta f_vy
        bcs +
        dec f_vy + 1
+       ldx #4                  ; drag: vy -= vy >> 6, vx and vz -= v >> 4 (ref_land.engine)
        ldy #2
fdrag   lda f_vel,x
        sta c_tmp
        lda f_vel + 1,x
-       asl c_tmp
        rol a
        dey
        bne -
        sta c_tmp               ; v >> 6 or v >> 4 fits a signed byte
        cmp #$80                ; (Y = 0)
        bcc +
        dey
+       sty c_tmp + 1
        lda f_vel,x
        sec
        sbc c_tmp
        sta f_vel,x
        lda f_vel + 1,x
        sbc c_tmp + 1
        sta f_vel + 1,x
        ldy #4
        dex
        dex
        bpl fdrag
        #fmove f_vx, f_xfrac, camx
        #fmove f_vz, f_zfrac, camz
        clc
        lda f_alt
        adc f_vy
        sta f_alt
        lda f_alt + 1
        adc f_vy + 1
        sta f_alt + 1
        cmp #F_ALTMAX
        bcc ftail
        lda #F_ALTMAX
        sta f_alt + 1
        lda #0
        sta f_alt
        sta f_vy
        sta f_vy + 1
ftail   lda #$34                ; the height map is under the I/O
        sta $01
        jsr cam_cells
        jsr fly_contact
        lda #$35
        sta $01
        rts

; fuel -= A, not below 0
fuel_sub
        sta c_tmp
        lda f_fuel
        sec
        sbc c_tmp
        sta f_fuel
        lda f_fuel + 1
        sbc #0
        sta f_fuel + 1
        bcs +
        lda #0
        sta f_fuel
        sta f_fuel + 1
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
        sbc prod + 1
        sta prod + 1
+       asl prod
        rol prod + 1
        asl prod
        rol prod + 1
        lda prod + 1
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
        adc f_vel + 1,x
        sta f_vel + 1,x
        rts

fly_contact
        lda fz                  ; ground under the craft
        clc
        adc #C_SHIPREL
        tay
        lda fx
        clc
        adc #64
        jsr ground              ; (leaves the tile in c_gix, the row behind it in c_giz)
        clc
        adc #F_GEAR
        sta f_floor
        lda f_mode
        cmp #CRASHED
        bne +
        jmp fsit
+       lda f_alt + 1           ; touching: alt <= floor * 256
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
        lda f_vy + 1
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
        lda c_giz               ; ... and over the pad
        sec
        sbc #1 + PADZ
        and #MAPMASK
        cmp #PADN
        bcs fcrash
        lda c_gix
        sec
        sbc #PADX
        and #MAPMASK
        cmp #PADN
        bcs fcrash
        lda #LANDED
        sta f_mode
        bne fsit
fcrash  lda #CRASHED
        sta f_mode
        lda #F_CRASH
        sta f_timer
fsit    lda f_floor             ; on the ground, at rest
        sta f_alt + 1
        ldx #5
        lda #0
        sta f_alt
-       sta f_vel,x
        dex
        bpl -
        lda f_mode              ; standing on the pad refuels
        cmp #LANDED
        bne fview
        lda f_fuel
        clc
        adc #F_REFUEL
        sta f_fuel
        lda f_fuel + 1
        adc #0
        sta f_fuel + 1
        cmp #>F_FUELMAX
        bcc fview
        lda #<F_FUELMAX
        sta f_fuel
        lda #>F_FUELMAX
        sta f_fuel + 1
        ; the camera follows the craft, not below F_CAMFLOOR; nearer the ground the craft moves
        ; down on the screen instead
fview   lda f_alt + 1
        clc
        adc #C_BELOW
        cmp #F_CAMFLOOR
        bcs +
        lda #F_CAMFLOOR
+       sta c_camh
        sec
        sbc f_alt + 1
        sta f_below             ; how far the craft is under the camera
        cmp #C_RBMAX            ; it is not seen from steeper than this
        bcc +
        lda #C_RBMAX
+       pha
        asl a
        sta c_rb2
        pla
        jsr fline
        sta c_yoff
        lda f_below
        jsr fline
        sec
        sbc c_yoff
        sta c_yoff              ; further down than that it only moves down
        rts

; the screen line of the craft's centre for A below the camera: A * C_RECIP0 >> 7
fline   ldy #C_RECIP0
        jsr umul
        asl prod
        lda prod + 1
        rol a
        rts

; carry set if |velocity at f_vel + X| > F_LANDVH
fslow   lda f_vel,x
        clc
        adc #<F_LANDVH
        tay
        lda f_vel + 1,x
        adc #>F_LANDVH          ; 0 .. 2 * F_LANDVH if slow enough (negative wraps high)
        cmp #>(2 * F_LANDVH)
        bne +
        cpy #<(2 * F_LANDVH + 1)
+       rts

; a line FUEL_H rows high, fuel >> FUEL_SH pixels long
fuel_line
        lda f_fuel
        asl a
        lda f_fuel + 1
        rol a                   ; >> 7
        bne +
        rts
+       clc
        adc #FUEL_X
        sta vxl + 1
        sta vxl + 2
        lda #FUEL_X
        sta vxl
        sta vxl + 3
        lda #FUEL_Y
        sta vyl
        sta vyl + 1
        lda #FUEL_Y + FUEL_H
        sta vyl + 2
        sta vyl + 3
        lda #0
        ldx #3
-       sta vxh,x
        sta vyh,x
        dex
        bpl -
        lda pidtab + FUEL_LEVEL ; the land ramp is the table's first
        sta tpat
        jmp tri_draw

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
f_fuel  .word 0
f_below .byte 0
