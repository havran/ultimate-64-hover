; The high scores, in the start-up code: shown after a game (with the three letters to enter if the score
; gets on the list) and from the start screen (F3). The list is kept in the REU, bank 2 at HS_REU, below
; the program's image: it outlives a restart and is tested by its sum, but nothing writes it to a disk.
;
;   hiscore   A = 1: a game is over, its points are in FSCORE; 0: only show the list

HS_N     = 8                    ; entries
HS_REU   = $1f00
HS_TOP   = 5                    ; the first one's row, the others two rows apart
HS_PLACE   = 11                   ; columns: the place, the name, the points
HS_NAME  = 15
HS_PTS   = 23
FSCORE   = $02f9                ; 2 bytes in page 2, outside the image (the bursts' variables in a game)
hs_ram   = $f9                  ; 2 bytes: the row's colours (st_cell: its characters)
HS_HOLD  = 8                    ; video frames between two steps while the stick is held
HS_WAIT  = 1500                 ; ... until the list goes by itself

hiscore sta hs_new
        lda #0
        sta $d020
        sta $d021
        lda #$ff
        sta hs_rank
        jsr hs_load
        jsr st_clear
        #st_print hs_s_title
        lda hs_new
        beq hs_show
        #st_print hs_s_yours
        lda #<(ST_SCR + 22 * 40)
        sta st_cell
        lda #>(ST_SCR + 22 * 40)
        sta st_cell + 1
        jsr hs_colours
        lda FSCORE
        sta hs_lo
        lda FSCORE + 1
        sta hs_hi
        lda #ST_CWHITE
        sta st_colour
        jsr hs_number
        ldx #0                  ; its place: before the first one with fewer points
-       lda hs_plo,x
        cmp FSCORE
        lda hs_phi,x
        sbc FSCORE + 1
        bcc hs_found
        inx
        cpx #HS_N
        bne -
hs_show jsr hs_draw
        #st_print hs_s_go
        jsr st_vic
        jmp hs_stay

hs_found
        stx hs_rank
        ldx #HS_N - 1           ; the ones after it a place down
-       cpx hs_rank
        beq +
        .for array in (hs_n1, hs_n2, hs_n3, hs_plo, hs_phi)
        lda array - 1,x
        sta array,x
        .next
        dex
        jmp -
+       lda #$41
        sta hs_n1,x
        sta hs_n2,x
        sta hs_n3,x
        lda FSCORE
        sta hs_plo,x
        lda FSCORE + 1
        sta hs_phi,x
        lda #0
        sta hs_pos
        sta hs_rep
        sta hs_key
        #st_print hs_s_enter
        jsr hs_draw
        jsr st_vic
        jsr st_unpressed        ; (the button may still be down from the flight)

hs_enter
        jsr hs_draw
        jsr st_frame
        jsr hs_letter           ; a key?
        cmp hs_key
        beq hs_stick            ; none, or the one still down
        sta hs_key
        cmp #0
        beq hs_stick
        cmp #HS_BACK
        beq hs_left
        cmp #HS_RET
        beq hs_right
        jsr hs_put
        jmp hs_right
hs_stick
        jsr st_space            ; the button (or SPACE): the next letter
        beq hs_fire
        lda #$ff
        sta $dc00
        lda $dc00
        and #$0f
        eor #$0f
        bne +
        sta hs_rep              ; let go
        jmp hs_enter
+       ldx hs_rep
        beq +
        dec hs_rep
        jmp hs_enter
+       ldx #HS_HOLD
        stx hs_rep
        lsr a
        bcs hs_up
        lsr a
        bcs hs_down
        lsr a
        bcc hs_right            ; (what is left is bit 3)
hs_left lda hs_pos
        beq +
        dec hs_pos
+       jmp hs_enter
hs_up   jsr hs_get              ; A .. Z, a dot
        cmp #$2e
        bne +
        lda #$40
+       cmp #$5a
        bne +
        lda #$2d
+       clc
        adc #1
        jsr hs_put
        jmp hs_enter
hs_down jsr hs_get
        cmp #$41
        bne +
        lda #$2f
+       cmp #$2e
        bne +
        lda #$5b
+       sec
        sbc #1
        jsr hs_put
        jmp hs_enter
hs_fire jsr hs_draw
        jsr st_unpressed
hs_right
        inc hs_pos
        lda hs_pos
        cmp #3
        beq +
        jmp hs_enter
+       jsr hs_save
        lda #0                  ; done: the list, without the hint
        ldx #39
-       sta ST_CRAM + 24 * 40,x
        dex
        bpl -
        #st_print hs_s_go
        jsr hs_draw

; until SPACE or fire, or half a minute has gone
hs_stay jsr st_unpressed
        lda #<HS_WAIT
        sta hs_lo
        lda #>HS_WAIT
        sta hs_hi
-       jsr st_frame
        jsr st_space
        beq +
        lda hs_lo
        bne hs_tick
        dec hs_hi
        bmi hs_out
hs_tick dec hs_lo
        jmp -
+       jsr st_unpressed
hs_out  lda #$0b
        sta $d011
        rts

; the letter at the cursor -> A, and back
hs_get  jsr hs_at
        lda (hs_ram),y
        rts
hs_put  pha
        jsr hs_at
        pla
        sta (hs_ram),y
        rts
hs_at   ldx hs_pos
        lda hs_names_lo,x
        sta hs_ram
        lda hs_names_hi,x
        sta hs_ram + 1
        ldy hs_rank
        rts
hs_names_lo .byte <hs_n1, <hs_n2, <hs_n3
hs_names_hi .byte >hs_n1, >hs_n2, >hs_n3

; the key down -> A: a screen code, HS_BACK, HS_RET or 0
HS_BACK = $ff
HS_RET  = $fe
hs_letter
        lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        ldy #0                  ; the entry of the table
        lda #$fe
        sta hs_col
hs_lcol lda hs_col
        sta $dc00
        lda $dc01
        ldx #8
-       lsr a
        bcs +
        pha
        lda hs_keys,y
        bne hs_lhit
        pla
+       iny
        dex
        bne -
        sec
        rol hs_col
        bcs hs_lcol
        lda #0
        rts
hs_lhit tax
        pla
        txa
        rts
        .enc "mixed"
hs_keys .byte HS_BACK, HS_RET, 0, 0, 0, 0, 0, 0
        .text "3WA4ZSE"
        .byte 0
        .text "5RD6CFTX7YG8BHUV9IJ0MKON"
        .byte 0
        .text "PL"
        .byte 0
        .text "."
        .byte 0, 0, 0
        .byte 0, 0, 0, 0, 0, 0, 0, 0
        .text "1"
        .byte 0, 0
        .text "2"
        .byte 0, 0
        .text "Q"
        .byte 0
        .enc "none"
        .cerror * - hs_keys != 64, "the table of the keys"

; ------------------------------------------------------------ the list on the screen
hs_draw lda #0
        sta hs_i
-       ldx hs_i
        lda hs_rows_lo,x
        sta st_cell
        lda hs_rows_hi,x
        sta st_cell + 1
        jsr hs_colours
        lda st_stripe,x
        cpx hs_rank
        bne +
        lda #ST_CWHITE
+       sta st_colour
        txa                     ; the place
        clc
        adc #$31
        ldy #HS_PLACE
        jsr hs_char
        lda #$2e
        iny
        jsr hs_char
        ldy #HS_NAME
        lda hs_n1,x
        jsr hs_char
        iny
        lda hs_n2,x
        jsr hs_char
        iny
        lda hs_n3,x
        jsr hs_char
        cpx hs_rank             ; the cursor: the letter in reverse
        bne +
        lda hs_pos
        cmp #3
        bcs +
        adc #HS_NAME
        tay
        lda (st_cell),y
        ora #$80
        sta (st_cell),y
+       lda hs_plo,x
        sta hs_lo
        lda hs_phi,x
        sta hs_hi
        jsr hs_number
        inc hs_i
        lda hs_i
        cmp #HS_N
        bne -
        rts
hs_rows_lo .byte <(ST_SCR + (HS_TOP + 2 * range(HS_N)) * 40)
hs_rows_hi .byte >(ST_SCR + (HS_TOP + 2 * range(HS_N)) * 40)

hs_colours
        lda st_cell
        sta hs_ram
        lda st_cell + 1
        clc
        adc #>(ST_CRAM - ST_SCR)
        sta hs_ram + 1
        rts

hs_char sta (st_cell),y
        lda st_colour
        sta (hs_ram),y
        rts

; the number hs_lo / hs_hi (kept by nobody) in the row's column HS_PTS
hs_number
        ldx #0
        ldy #HS_PTS
hs_ndig lda #$30
        sta hs_digit
-       lda hs_lo
        sec
        sbc pow_lo,x            ; (mission.asm)
        pha
        lda hs_hi
        sbc pow_hi,x
        bcc +
        sta hs_hi
        pla
        sta hs_lo
        inc hs_digit
        bne -
+       pla
        lda hs_digit
        jsr hs_char
        iny
        inx
        cpx #5
        bne hs_ndig
        rts

; ------------------------------------------------------------ the list in the REU
hs_load ldx #$91
        jsr hs_dma
        jsr hs_sum
        cmp hs_check
        bne hs_first
        lda hs_tab
        cmp #HS_MAGIC
        beq +
hs_first
        ldx #HS_BYTES - 1       ; none there: the list to begin with
-       lda hs_default,x
        sta hs_tab,x
        dex
        bpl -
+       rts

hs_save jsr hs_sum
        sta hs_check
        ldx #$90
hs_dma  ldy #8
-       lda hs_regs,y
        sta $df02,y
        dey
        bpl -
        stx $df01
        rts
hs_regs .word hs_tab, HS_REU
        .byte 2
        .word HS_BYTES + 1
        .byte 0, 0

hs_sum  ldx #HS_BYTES - 1       ; (any one bit that changes shows)
        lda #$5a
-       cmp #$80                ; a turn of the eight bits
        rol a
        eor hs_tab,x
        dex
        bpl -
        rts

HS_MAGIC = $c6
hs_first_n = ("ACE", "SKY", "JET", "ORB", "FLY", "PAD", "C64", "TRY")
hs_first_p = (3000, 2500, 2000, 1500, 1000, 600, 300, 100)
        .enc "mixed"
hs_default
        .byte HS_MAGIC
        .for k = 0, k < 3, k += 1
        .for i = 0, i < HS_N, i += 1
        .text hs_first_n[i][k]
        .next
        .next
        .byte <hs_first_p
        .byte >hs_first_p
        .enc "none"
HS_BYTES = * - hs_default
hs_tab  .fill 1, 0
hs_n1   .fill HS_N, 0
hs_n2   .fill HS_N, 0
hs_n3   .fill HS_N, 0
hs_plo  .fill HS_N, 0
hs_phi  .fill HS_N, 0
hs_check .byte 0
        .cerror hs_check - hs_tab != HS_BYTES, "the list's bytes"

hs_s_title #st_str 2, 13, ST_CYELLOW, "HIGH SCORES"
hs_s_yours #st_str 22, HS_PLACE, ST_CGREY, "Your score"
hs_s_enter #st_str 24, 4, ST_CLGREEN, "Stick or keys: your three letters"
hs_s_go    #st_str 24, 4, ST_CLGREEN, "          SPACE or fire          "

hs_new  .byte 0
hs_rank .byte 0                 ; the new entry's place, $ff: none
hs_pos  .byte 3                 ; the letter being entered, 3: none
hs_rep  .byte 0
hs_key  .byte 0
hs_col  .byte 0
hs_i    .byte 0
hs_lo   .byte 0
hs_hi   .byte 0
hs_digit .byte 0
