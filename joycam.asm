; The camera flown by the joystick: shared by lander.asm and mega/land.asm (ref/lander.py
; camera_step).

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

