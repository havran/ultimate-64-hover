; Code that lives in the stack's page, which the program hardly uses: in the picture's memory after the
; start-up code, copied by start_up (land.asm) once the maps are in the REU.
;
;   demo_in  the joystick of the demo from a tape in the REU
;   sc_hurt  one more hit on a saucer, and its points
;
; The stack of the program is not deeper than 20 bytes (measured with the TEST build: 12, and the
; interrupt's 6), the code takes the page from $0100 up to $0100 + DEMO_MAX.

; ------------------------------------------------------------ page 1
; The demo: a tape of (stick, ticks) pairs in the REU (bank 2), the stick bits of a tick as buttons
; would give them. Any real input (or the end of the tape) ends the demo with a new game.
DEMOV   = $02f3
demo    = DEMOV                 ; 1 while the demo plays
tp_val  = DEMOV + 1             ; the tape's entry: the stick ...
tp_cnt  = DEMOV + 2             ; ... for this many more ticks (the DMA brings both)
tp_lo   = DEMOV + 3             ; the next entry in the REU
tp_hi   = DEMOV + 4
        .cerror DEMOV + 5 > $0300, "the demo's variables do not fit page 2"

DEMO_MAX = 160                  ; bytes of code under the stack's reach
low1_load
        .logical $0100
demo_in lda demo
        beq demo_out
        lda joyval              ; a real input: the demo is over
        bne demo_stop
        lda tp_cnt
        bne demo_have
        lda #<tp_val            ; the next entry: two bytes from the REU
        sta $df02
        lda #>tp_val
        sta $df03
        lda tp_lo
        sta $df04
        lda tp_hi
        sta $df05
        lda #2                  ; bank 2
        sta $df06
        sta $df07               ; two bytes
        lda #0
        sta $df08
        sta $df0a               ; both addresses count up
        lda #$91                ; REU -> C64, now
        sta $df01
        lda tp_lo
        clc
        adc #2
        sta tp_lo
        bcc +
        inc tp_hi
+       lda tp_cnt
        beq demo_stop           ; no ticks: the end of the tape
demo_have
        dec tp_cnt
        lda tp_val
        sta joyval
demo_out
        rts
demo_stop
        lda #0
        sta demo
        jmp game_new

; one more hit (an entry that is another block's goes); the third one brings it down: 300, 200, 100
; points, and the bar redraws the score
sc_hurt jsr sd_idx
        beq +
        lda sc_bz
        sta sd_b,x
        lda sc_bxm
        sta sd_a,x
+       lda sd_a,x
        clc
        adc #$40
        sta sd_a,x
        cmp #$c0
        bcc sc_hurt_out
        inc m_dirty
        lda #4                  ; (4 - size) times the points: the small ones are the hard ones
        sec
        sbc sc_m
        tax
-       clc
        lda m_score
        adc #SAUCER_POINTS
        sta m_score
        bcc +
        inc m_score + 1
+       dex
        bne -
sc_hurt_out
        rts
        .cerror * > $0100 + DEMO_MAX, "the demo's code is longer than the stack allows"
        .here
low1_end
