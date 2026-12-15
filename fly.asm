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
        lda #0                  ; a new game: no score
        ldx #4
-       sta f_score,x
        dex
        bpl -
fly_restart                     ; after a crash the score stays
        lda #0
        sta f_blink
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
        sta f_armed
        jsr shots_clear
        lda #<F_FUELMAX
        sta f_fuel
        lda #>F_FUELMAX
        sta f_fuel+1
        lda #LANDED
        sta f_mode
        jmp plume_clear

; The physics runs once per video frame (50 or 60 a second). A picture that stays for
; nsteps video frames (2 at 25/30 fps) gets nsteps ticks: every tick but the last is
; fly_step and the contact with the ground, the last one is fly_step here and the contact
; in craft_setup (ref/lander_fly.py: fly_step applied nsteps times).
fly_ticks
        ldx nsteps
        beq ftdone              ; no video frame since the last picture (no sync): nothing moves
        dex
        bne +
        jmp fly_step
+       stx f_left
-       jsr fly_step
        jsr cam_cells
        jsr fly_contact
        dec f_left
        bne -
        jmp fly_step
ftdone  rts

fly_step
        inc f_blink
        lda #0                  ; no exhaust unless the engine works
        sta f_emit
        lda #$ff                ; port A all high: the joystick pulls lines low
        sta $dc00
        lda $dc00
        and joyinj
        eor #$ff
        and #$1f
        sta joyval              ; bit 0 up, 1 down, 2 left, 3 right, 4 fire, 5 shoot (shot_key)
        jsr shot_key
        lda f_mode
        cmp #CRASHED
        bne falive
        dec f_timer
        bne +
        jmp fly_restart         ; try again from the pad, with a full tank
+       lda c_yaw               ; tumble
        clc
        adc #16
        sta c_yaw
        jmp fly_tail
falive  jsr craft_steer
        lda f_fuel              ; an empty tank: no thrust at all
        ora f_fuel+1
        bne fpower
        jmp fnothrust
fpower
        lda f_mode              ; sideways thrust: always in the air, on the ground only with fire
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
        lda m_x1                ; the exhaust goes the other way than the push: x1 >> 4
        .for i in range(4)
        cmp #$80
        ror a
        .next
        sta f_exv
        lda m_z1                ; forward is towards the camera, down the screen: -z1 >> 5
        eor #$ff
        clc
        adc #1
        .for i in range(5)
        cmp #$80
        ror a
        .next
        sta f_vyb
        lda joyval              ; the stick pushes: a quarter of the fuel and one particle
        and #15
        beq fnostick
        lda #F_EMITS
        sta f_emit
        lda #F_SIDEBURN
        jsr fuel_sub
fnostick
        lda joyval              ; fire: up
        and #16
        beq fnothrust
        lda #F_UP
        ldx #f_vy - f_vel
        jsr fadd
        lda #F_EMITH
        sta f_emit
        lda f_vyb
        clc
        adc #F_HVY
        sta f_vyb
fburn   lda #F_BURN
        jsr fuel_sub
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
+       jmp fly_tail

fly_tail
        jsr shots_step          ; ... after the craft has moved
        jmp plume_step

; fuel -= A, not below 0
fuel_sub
        sta c_tmp
        lda f_fuel
        sec
        sbc c_tmp
        sta f_fuel
        lda f_fuel+1
        sbc #0
        sta f_fuel+1
        bcs +
        lda #0
        sta f_fuel
        sta f_fuel+1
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

.if OBJECTS
; f_floor += the height of the object on the tile under the craft, if the craft is over its
; footprint (a margin of 2 or 8 from each tile edge, the same as the reference)
fly_object
        ldx f_ctz
        lda ocount,x
        beq fo_none
        sta f_on
        lda ostart_lo,x
        clc
        adc #<olist
        sta c_gptr
        lda ostart_hi,x
        adc #>olist
        sta c_gptr+1
        ldy #0
fo_next lda (c_gptr),y
        cmp f_ctx
        beq fo_found
        iny
        iny
        dec f_on
        bne fo_next
fo_none rts
fo_found
        iny
        lda (c_gptr),y          ; kind
        tax
        lda okmore,x
        bmi fo_wide
        lda #8                  ; footprint shift 2: margin 8
        bne fo_m
fo_wide lda #2                  ; footprint shift 4: margin 2
fo_m    sta f_om
        lda f_cfx
        jsr fo_inside
        bcs fo_none
        lda f_cfz
        jsr fo_inside
        bcs fo_none
        lda f_floor
        clc
        adc okh,x
        sta f_floor
        rts
; carry clear if f_om <= A <= 32 - f_om (clobbers Y)
fo_inside
        cmp f_om
        bcc fo_out
        tay
        lda #32
        sec
        sbc f_om
        sty f_pos
        cmp f_pos
        bcs fo_in
fo_out  sec
        rts
fo_in   clc
        rts
.endif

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
        pha
.if OBJECTS
        lda c_gfx               ; where in the tile (0..31), for the objects
        sta f_cfx
        lda c_gt
        and #31
        sta f_cfz
.endif
        lda c_gix               ; the tile under the craft (later ground() calls move c_gix)
        sta f_ctx
        lda c_giz
        sec
        sbc #1
        and #MAPMASK
        sta f_ctz
        pla
        clc
        adc #F_GEAR
        sta f_floor
.if OBJECTS
        jsr fly_object          ; an object under the craft lifts the floor: touching it is a crash
.endif
        lda f_mode
        cmp #CRASHED
        bne fnocrash
        jmp fsit
fnocrash
        lda f_alt+1             ; touching: alt <= floor * 256
        cmp f_floor
        bcc ftouch
        bne fabove
        lda f_alt
        beq ftouch
fabove  lda #FLYING
        sta f_mode
        lda f_alt+1             ; high enough for a landing to count
        sec
        sbc f_floor
        cmp #F_ARM
        bcc +
        lda #1
        sta f_armed
+       jmp fview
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
        lda f_armed             ; score: +100 once per flight
        bne fscore
        jmp fsit
fscore
        lda #0
        sta f_armed
        ldx #2                  ; the hundreds digit of the five
-       inc f_score,x
        lda f_score,x
        cmp #10
        bcc fsit
        lda #0
        sta f_score,x
        dex
        bpl -
        jmp fsit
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
        lda f_mode              ; standing on the pad refuels
        cmp #LANDED
        bne fview
        lda f_fuel
        clc
        adc #F_REFUEL
        sta f_fuel
        lda f_fuel+1
        adc #0
        sta f_fuel+1
        cmp #>F_FUELMAX
        bcc fview
        lda #<F_FUELMAX
        sta f_fuel
        lda #>F_FUELMAX
        sta f_fuel+1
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
        jmp shots_view          ; where the shots are on this picture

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
; the sprites of the picture now shown, through the multiplexer (mux.asm): the craft's four
; sprites on hardware sprites 0 to 3, the exhaust's on 4 to 7 (pinned), whatever else (mx_game) on
; any hardware sprite that is free at that height
craft_show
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
        sta cs_col
        jsr mx_clear
        lda #7
        sta cs_k
cs_lp   jsr mx_new              ; X = the new entry (the list has room: 8 of 16)
        ldy cs_k
        lda mx_cx,y
        clc
        adc #<C_SPRITE_X
        sta vs_xlo,x
        lda #0
        sta vs_xhi,x
        lda mx_cy,y
        clc
        adc c_spry
        sta vs_y,x
        lda mx_cptr,y
        sta vs_ptr,x
        lda mx_chw,y
        sta vs_hw,x
        cpy #4
        lda #PL_IND
        bcs +
        lda cs_col
+       sta vs_col,x
        dec cs_k
        bpl cs_lp
        jsr mx_game
        sei
        lda #$f8
        sta mx_scr
        lda backhi              ; the picture shown is the one just drawn
        and #$80
        ora #$43                ; its sprite pointers: $43f8 or $c3f8
        sta mx_scr+1
        jsr mx_commit
        jsr mx_prime
        cli
        rts

; bullets and enemies will add their entries here (any hardware sprite that is free)
.if MUXTEST
mx_game ldy #MT_N - 1
-       jsr mx_new
        bcs +
        lda mt_x,y
        sta vs_xlo,x
        lda mt_xhi,y
        sta vs_xhi,x
        lda mt_y,y
        sta vs_y,x
        lda mt_ptr,y
        sta vs_ptr,x
        lda mt_col,y
        sta vs_col,x
        lda #$ff
        sta vs_hw,x
+       dey
        bpl -
        jmp shots_game
.else
mx_game jmp shots_game
.fi

cs_k    .byte 0
cs_col  .byte 0
mx_cx   .byte 0, 24, 0, 24, 0, 24, 0, 24            ; the craft: top left and right, bottom left and right
mx_cy   .byte 0, 0, 21, 21, PL_DY, PL_DY, PL_DY + 21, PL_DY + 21
mx_cptr .byte SPRPTR, SPRPTR + 1, SPRPTR + 2, SPRPTR + 3, PLUMEPTR, PLUMEPTR + 1, PLUMEPTR + 2, PLUMEPTR + 3
mx_chw  .byte 1, 4, 0, 3, 2, 5, 1, 4            ; lander_mux.CRAFT_HW: the exhaust's bottom reuses the craft top's sprite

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
f_fuel  .word 0
f_score .fill 5                 ; decimal digits, most significant first
f_armed .byte 0
f_ctx   .byte 0                 ; map column and row under the craft
f_ctz   .byte 0
f_blink .byte 0                 ; counts frames, for the blinking radar marks
nsteps  .byte 1                 ; physics ticks for the next picture (wait_flip sets it: video frames since the last flip)
f_left  .byte 0
f_below .byte 0
f_cfx   .byte 0                 ; position in the tile under the craft (OBJECTS)
f_cfz   .byte 0
f_om    .byte 0
f_on    .byte 0
f_pos   .byte 0
