; The sound (spec: mega/sound.py), once a picture, with $01 = $35 (the SID is at $d400). This
; part notes what has happened and drives the engine's voice; the tunes and the warnings are in
; sound_hud.asm.

sound   ldx #255                ; the tune to start: none
        lda f_mode
        cmp #CRASHED
        bne sland
        cmp snd_mode
        beq skeep
        ldx #SK_CRASH
        lda m_lives
        bne skeep
        ldx #SK_OVER
        bne skeep
sland   cmp #LANDED             ; touched down (not: put back after a crash)
        bne skeep
        lda snd_mode            ; FLYING = 0
        bne skeep
        ldx #SK_THUD
        lda m_visited
        cmp snd_vis
        bne +
        lda m_visited + 1
        cmp snd_vis + 1
        beq skeep
+       ldx #SK_PAD             ; a pad not visited before
        lda m_target
        bpl skeep
        ldx #SK_WIN             ; no target left
skeep   lda f_mode
        sta snd_mode
        lda m_visited
        sta snd_vis
        lda m_visited + 1
        sta snd_vis + 1
        cpx #255
        beq +
        stx snd_at
        lda #0
        sta snd_left
+       jsr snd_tune

        lda f_emit              ; voice 1: the engine
        beq squiet
        ldx #SK_HOVER
        cmp #F_EMIT_HOVER
        beq +
        ldx #SK_SIDE
+       stx $d401
        lda #$81
        bne +
squiet  lda #$80
+       sta $d404
        jmp snd_warn
