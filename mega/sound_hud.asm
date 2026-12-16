; The rest of the sound (spec: mega/sound.py), in two more blocks of 96 bytes behind the pixels of
; the bar's rows, as the bar's tables are (land.asm loads them there).

        .logical HUDTAB + 4 * 256
; voice 3: the tune from the byte snd_at of tunes (255: none), three bytes a note
snd_tune
        ldx snd_at
        cpx #255
        beq tdone
        lda snd_left
        bne tcount
        lda tunes,x
        beq tend
        and #$fe                ; the gate off and on again
        sta $d412
        lda tunes + 1,x
        sta $d40f
        lda tunes,x
        sta $d412
        sta snd_ctrl
        lda tunes + 2,x
        sta snd_left
        txa
        clc
        adc #3
        sta snd_at
tcount  dec snd_left
tdone   rts
tend    lda snd_ctrl            ; the last note rings out
        and #$fe
        sta $d412
        lda #255
        sta snd_at
        rts

snd_mode .byte LANDED           ; f_mode and m_visited of the last picture
snd_vis  .word 1
snd_at   .byte 255
snd_left .byte 0
snd_ctrl .byte 0
snd_beep .byte 0
        .cerror * > HUDTAB + 4 * 256 + 96, "the tunes' player does not fit its block"
        .fill HUDTAB + 4 * 256 + 96 - *, 0
        .here

        .logical HUDTAB + 5 * 256
; voice 2: beeps, low over the ground too fast, or with little fuel left
snd_warn
        inc snd_beep
        lda f_mode              ; FLYING = 0
        bne wquiet
        lda f_alt + 1
        sec
        sbc f_floor
        cmp #SK_WARN_HEIGHT
        bcs wfuel
        lda f_vy
        clc
        adc #<F_LANDVY
        lda f_vy + 1
        adc #>F_LANDVY
        bmi wfast
        ldx #f_vx - f_vel
        jsr fslow
        bcs wfast
        ldx #f_vz - f_vel
        jsr fslow
        bcc wfuel
wfast   lda #SK_WARN_FH
        sta $d408
        lda snd_beep
        and #2
        bne won
        beq wquiet
wfuel   lda f_fuel + 1
        cmp #SK_FUEL_LOW
        bcs wquiet
        lda #SK_FUEL_FH
        sta $d408
        lda snd_beep
        and #15
        cmp #3
        bcs wquiet
won     lda #$41
        .byte $2c               ; bit: skip the next instruction
wquiet  lda #$40
        sta $d40b
        rts
        .cerror * > HUDTAB + 5 * 256 + 96, "the warnings do not fit their block"
        .fill HUDTAB + 5 * 256 + 96 - *, 0
        .here
