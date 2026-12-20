; The start screen, in the start-up code (the picture's memory: gone once the game runs).
;
; check_machine  finds out what the program runs on and whether it has what it needs, shows that
;                in text with the ROM's characters and waits for SPACE or fire. With something missing
;                SPACE checks again (the settings can be changed in the Ultimate's menu meanwhile).
;                Leaves `ntsc` set, the display off.
; set_timing     the display's waits for NTSC (engine.asm)
;
; go (a byte here): anything but 0 does what SPACE does (mega/run.py writes it over the network).

ST_SCR     = $0400
ST_CRAM    = $d800
st_txt     = $fb           ; 2 bytes: the string
st_cell    = $fd           ; 2 bytes: where it goes

ST_UCI_CTRL = $df1c        ; the Ultimate's command interface: control / status
ST_UCI_ID   = $df1d        ; reads $c9; written: the command
ST_UCI_DATA = $df1e
ST_UCI_STAT = $df1f

; colours
ST_CK      = 0             ; black
ST_CWHITE  = 1
ST_CRED    = 2
ST_CCYAN   = 3
ST_CGREEN  = 5
ST_CYELLOW = 7
ST_CORANGE = 8
ST_CLRED   = 10
ST_CGREY   = 12
ST_CLGREEN = 13
ST_CLBLUE  = 14
ST_CLGREY  = 15

ST_NEXT    = $ff           ; as a string's row: the next free row for messages
ST_LABEL   = 2             ; column of the labels
ST_VALUE   = 14            ; ... and of what was found

        .enc "mixed"    ; screen codes of the ROM's upper and lower case characters
        .cdef " ?", $20
        .cdef "@@", $00
        .cdef "az", $01
        .cdef "AZ", $41
        .enc "none"

st_print   .macro
        lda #<(\1)
        ldy #>(\1)
        jsr st_prstr
        .endm

check_machine
        lda #0
        sta st_go
        sta demo
        sta st_idle
        sta $d020
        sta $d021
st_pace lda #50                 ; video frames before each line of the check list: a second
        sta st_beat
        lda #40                 ; the turbo comes some seconds after a program starts (measured on
        sta st_patience         ; an Ultimate 64-II: 2.5 s): measure that often before saying no
        lda WARM                ; started again from the REU: the turbo is on, the list at once
        beq st_again
        lda #0
        sta st_beat
        lda #3
        sta st_patience
st_again   lda #$0b             ; display off while measuring the video
        sta $d011
        jsr st_vdetect
        jsr st_rdetect
        jsr st_ndetect
        lda #0
        sta ntsc
        lda st_video
        cmp #2
        bne +
        inc ntsc
+       lda #0
        sta st_shown
        lda #$ff                ; the turbo: not known yet
        sta st_turbo
        jsr st_show             ; the title and the help

st_list ldx st_beat             ; the lines one by one
        beq +
-       txa
        pha
        jsr st_frame
        pla
        tax
        dex
        bne -
+       inc st_shown
        ldx st_shown
        jsr st_item
        lda st_shown
        cmp #3                  ; the turbo's line stays "waiting..." until it is on
        bne +
        jsr st_turbowait
        ldx #3
        jsr st_item
+       lda st_shown
        cmp #4
        bne st_list
        inc st_shown            ; all of them: the verdict
        jsr st_verdict
        lda #0                  ; a later check shows everything at once
        sta st_beat
        lda #3
        sta st_patience

        jsr st_unpressed
st_wait lda st_go
        bne st_done
        jsr st_space
        beq st_done
        jsr st_anykey           ; the demo: F1, or no key for about 10 seconds (250 turns of this loop)
        beq st_quiet
        lda #0
        sta st_idle
        jsr st_dkey             ; F1, if the machine is fit
        beq st_demo
        lda $dc01               ; F3 is in the same column
        and #$20
        bne +
        lda #0
        jsr hiscore             ; (hiscore.asm)
        jmp st_again
st_quiet
        inc st_idle
        lda st_idle
        cmp #250
        bcc +
st_demo lda st_missing
        bne +
        lda #1
        sta demo
        bne st_done
+       jsr st_tdetect          ; the setting can change meanwhile (the Ultimate's menu)
        cmp st_turbo
        beq +
        sta st_turbo
        jsr st_draw
+       jsr st_frame
        jsr st_frame
        jmp st_wait
st_done lda #0
        sta st_go
        jsr st_unpressed
        lda st_missing
        beq +
        jmp st_again
+       lda #$0b                ; dark until the game's picture is set up
        sta $d011
        rts

; measure until the turbo is there, or give up
st_turbowait
-       jsr st_tdetect
        cmp #2
        beq +
        jsr st_frame
        jsr st_frame
        dec st_patience
        bne -
+       lda st_found
        sta st_turbo
        rts

; the screen, shown in text: VIC bank 0, screen $0400, the ROM's lower case characters
st_show jsr st_draw
st_vic  lda $dd02
        ora #3
        sta $dd02
        lda $dd00
        ora #3
        sta $dd00
        lda #$17
        sta $d018
        lda #$c8
        sta $d016
        lda #$1b
        sta $d011
        rts

; Z set while SPACE or the fire button of the joystick in port 2 is down
st_space   lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        lda #$7f
        sta $dc00
        lda $dc01
        and #$10
        beq +
        lda #$ff                ; no column of the keyboard: the joystick alone
        sta $dc00
        lda $dc00
        and #$10
+       rts

; Z set while F1 is down
st_dkey    lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        lda #$fe                ; column 0: F1 is its bit 4
        sta $dc00
        lda $dc01
        and #$10
        rts

; Z set while no key is down (all the columns at once)
st_anykey  lda #$ff
        sta $dc02
        lda #0
        sta $dc03
        sta $dc00
        lda $dc01
        cmp #$ff
        rts

; until SPACE and fire are up for a frame
st_unpressed
        jsr st_space
        beq st_unpressed
        jsr st_frame
        jsr st_space
        beq st_unpressed
        rts

; wait about a video frame
st_frame   ldx #<20000
        ldy #>20000
        jsr st_timer
-       lda $dd0e
        lsr a
        bcs -
        rts

; start CIA 2's timer A once, from X / Y down, at 1 MHz whatever the CPU runs at
st_timer   stx $dd04
        sty $dd05
        lda #$19
        sta $dd0e
        rts

; ------------------------------------------------------------ PAL or NTSC
; video = 1: PAL (312 lines of 63 cycles), 2: NTSC (263 of 65), 0: something else
st_vdetect ldx #<40000             ; two frames and more: the highest raster line past 255
        ldy #>40000
        jsr st_timer
        lda #0
        sta st_maxline
-       lda $d011
        bpl +
        lda $d012
        ldx $d011
        bpl +                   ; wrapped meanwhile
        cmp st_maxline
        bcc +
        sta st_maxline
+       lda $dd0e
        lsr a
        bcs -

-       lda $d011               ; the CIA's cycles in the 100 lines from line 10
        bmi -
        lda $d012
        cmp #9
        bne -
-       lda $d012
        cmp #10
        bne -
        ldx #$ff
        ldy #$ff
        jsr st_timer
-       lda $d012
        cmp #110
        bne -
        lda #0
        sta $dd0e
        sta st_video
        lda $dd05
        eor #$ff                ; high byte of the cycles gone: 6300 -> $18, 6500 -> $19
        ldx st_maxline
        cpx #30                 ; line 311: low byte 55; line 262: 6
        bcc +
        cmp #$18
        bne st_vdone
        inc st_video
        rts
+       cmp #$19
        bne st_vdone
        lda #2
        sta st_video
st_vdone   rts

; ------------------------------------------------------------ the CPU's speed
; st_found, A = 2: 64 MHz (what the display needs), 1: about 48, 0: less
st_tdetect lda #TURBO
        sta $d031
        lda #1
        sta $d030
        ldx #$ff
        ldy #$ff
        jsr st_timer
        ldx #0                  ; 41000 cycles
        ldy #32
-       dex
        bne -
        dey
        bne -
        lda #0
        sta $dd0e
        sta st_found
        lda $dd05               ; the CIA's cycles gone: about 650 at 64 MHz, 870 at 48, a few
        eor #$ff                ; bad lines' worth more with the display on
        sta st_cell + 1
        lda $dd04
        eor #$ff
        sta st_cell
        ldx #2
-       lda st_cell
        cmp st_limlo - 1,x
        lda st_cell + 1
        sbc st_limhi - 1,x
        bcc +                   ; below this limit
        dex
        bne -
+       stx st_found
        txa
        rts
st_limlo   .byte <1200, <800       ; below 800: 2 (the second), below 1200: 1
st_limhi   .byte >1200, >800

; ------------------------------------------------------------ the REU
; reu = 1: a byte goes there and back
st_rdetect lda #0
        sta st_reu
        lda #$5a
        jsr st_rtry
        bne +
        lda #$a5
        jsr st_rtry
        bne +
        inc st_reu
+       rts

st_rtry    sta st_rbyte
        ldx #$90                ; C64 -> REU
        jsr st_rdma
        lda st_rbyte
        sta st_rwant
        eor #$ff
        sta st_rbyte
        ldx #$91                ; REU -> C64
        jsr st_rdma
        lda st_rbyte
        cmp st_rwant
        rts

st_rdma    lda #<st_rbyte
        sta $df02
        lda #>st_rbyte
        sta $df03
        lda #0
        sta $df04
        sta $df05
        sta $df08
        sta $df09
        sta $df0a
        lda #1                  ; bank 1 (the game fills it after this)
        sta $df06
        sta $df07               ; one byte
        stx $df01
        rts

; ------------------------------------------------------------ the model (the command interface)
; name: what the firmware calls itself (GET_HWINFO of the control target), empty without one
st_ndetect lda #0
        sta st_namelen
        lda ST_UCI_ID
        cmp #$c9
        bne st_ndone
        lda #$30                ; idle: no state bits
        jsr st_uci_clear
        beq +
        lda #$04                ; abort what was left over
        sta ST_UCI_CTRL
        lda #$34
        jsr st_uci_clear
        bne st_ndone
+       lda #$04                ; the control target,
        sta ST_UCI_ID
        lda #$28                ; GET_HWINFO,
        sta ST_UCI_ID
        lda #0                  ; the product
        sta ST_UCI_ID
        lda #1                  ; push the command
        sta ST_UCI_CTRL
        lda #$20                ; data there
        jsr st_uci_set
        bne st_nfail
        ldx #0
-       lda ST_UCI_CTRL
        bpl +
        lda ST_UCI_DATA
        cpx #24
        bcs -
        sta st_name,x
        inx
        bne -
+       stx st_namelen
-       lda ST_UCI_CTRL
        and #$40
        beq +
        lda ST_UCI_STAT
        jmp -
+       lda #$02                ; data accepted
        sta ST_UCI_CTRL
st_ndone   rts
st_nfail   lda #$04
        sta ST_UCI_CTRL
        rts

; wait until none / one of the bits A of the status are set; Z set: done, clear: gave up
st_uci_clear
        sta st_mask
        lda #$d0                ; bne
        bne st_uwait
st_uci_set sta st_mask
        lda #$f0
st_uwait   sta st_utest
        lda #0
        sta st_count
        sta st_count + 1
        lda #4                  ; (about 0.1 s at 64 MHz)
        sta st_count + 2
-       lda ST_UCI_CTRL
        and st_mask
st_utest   bne +                   ; bne: a bit is set; beq: all are clear
        lda #0
        rts
+       dec st_count
        bne -
        dec st_count + 1
        bne -
        dec st_count + 2
        bne -
        lda #1
        rts

; ------------------------------------------------------------ the screen
st_draw jsr st_clear
        ldx #31                 ; a stripe under the title
-       lda #$40                ; the horizontal line character
        sta ST_SCR + 2 * 40 + 4,x
        txa
        lsr a
        lsr a
        and #7
        tay
        lda st_stripe,y
        sta ST_CRAM + 2 * 40 + 4,x
        dex
        bpl -
        jmp st_drawn

; the whole screen blank
st_clear ldx #0
-       lda #$20
        sta ST_SCR,x
        sta ST_SCR + 250,x
        sta ST_SCR + 500,x
        sta ST_SCR + 750,x
        lda #ST_CK
        sta ST_CRAM,x
        sta ST_CRAM + 250,x
        sta ST_CRAM + 500,x
        sta ST_CRAM + 750,x
        inx
        cpx #250
        bne -
        rts

st_drawn
        #st_print st_s_title
        #st_print st_s_help
        #st_print st_s_help2
        #st_print st_s_help3
        #st_print st_s_help4
        #st_print st_s_help5
        #st_print st_s_help6
        lda #0                  ; the lines of the check list shown so far
        sta st_line
-       lda st_line
        cmp st_shown
        beq +
        cmp #4
        beq +
        inc st_line
        ldx st_line
        jsr st_item
        jmp -
+       lda st_shown
        cmp #5
        beq st_verdict
        #st_print st_s_wait
        rts

; what is missing and how to get it, and the prompt
st_verdict
        lda #17
        sta st_mrow
        lda #0
        sta st_missing
        lda st_video
        bne +
        inc st_missing
        #st_print st_s_video
+       lda st_turbo
        cmp #2
        beq st_vreu
        inc st_missing
        cmp #1
        bne +
        #st_print st_s_need64
        jmp st_vreu
+       #st_print st_s_fix_t1
        #st_print st_s_fix_t2
        #st_print st_s_fix_t3
st_vreu lda st_reu
        bne +
        inc st_missing
        #st_print st_s_fix_r1
        #st_print st_s_fix_r2
        #st_print st_s_fix_r3
+       lda st_missing
        bne +
        #st_print st_s_start
        #st_print st_s_start2
        rts
+       #st_print st_s_retry
        rts

; line X (1 .. 4) of the check list
st_item dex
        bne st_i2
        #st_print st_s_labels
        lda st_video
        cmp #1
        bne +
        #st_print st_s_pal
        rts
+       cmp #2
        bne +
        #st_print st_s_ntsc
        rts
+       #st_print st_s_other
        rts
st_i2   dex
        bne st_i3
        #st_print st_s_l3
        ldx st_namelen             ; the model
        bne st_model
        lda ST_UCI_ID           ; the command interface switched off: say so
        cmp #$c9
        bne st_noif
        #st_print st_s_nomodel
        rts
st_noif #st_print st_s_noif
        rts
st_model
-       dex                     ; ASCII to screen code
        lda st_name,x
        cmp #$60
        bcc +
        sec
        sbc #$60
+       sta ST_SCR + 5 * 40 + ST_VALUE,x
        lda #ST_CWHITE
        sta ST_CRAM + 5 * 40 + ST_VALUE,x
        txa
        bne -
        rts
st_i3   dex
        bne st_i4
        #st_print st_s_l4
        lda st_turbo
        bpl +
        #st_print st_s_tcheck
        rts
+       cmp #2
        bne +
        #st_print st_s_t64
        rts
+       cmp #1
        bne +
        #st_print st_s_t48
        rts
+       #st_print st_s_toff
        rts
st_i4   #st_print st_s_l5
        lda st_reu
        beq +
        #st_print st_s_reuyes
        rts
+       #st_print st_s_reuno
        rts

; print the string at A (low), Y (high): row, column, colour, text, 0
st_prstr   sta st_txt
        sty st_txt + 1
        ldy #0
        lda (st_txt),y
        cmp #ST_NEXT
        bne +
        lda st_mrow
        inc st_mrow
+       tax                     ; the cell: the screen + 40 * row + column
        lda #<ST_SCR
        sta st_cell
        lda #>ST_SCR
        sta st_cell + 1
st_rows dex
        bmi st_rowed
        lda st_cell
        clc
        adc #40
        sta st_cell
        bcc st_rows
        inc st_cell + 1
        bne st_rows
st_rowed
+       iny
        lda (st_txt),y             ; column
        clc
        adc st_cell
        sta st_cell
        bcc +
        inc st_cell + 1
+       iny
        lda (st_txt),y
        sta st_colour
        lda st_txt                 ; past the three bytes
        clc
        adc #3
        sta st_txt
        bcc +
        inc st_txt + 1
+       ldy #0
-       lda (st_txt),y
        beq +
        sta (st_cell),y
        lda st_cell + 1            ; the colour RAM of the same cell
        pha
        clc
        adc #>(ST_CRAM - ST_SCR)
        sta st_cell + 1
        lda st_colour
        sta (st_cell),y
        pla
        sta st_cell + 1
        iny
        bne -
+       rts

st_str     .macro
        .byte \1, \2, \3
        .enc "mixed"
        .text \4
        .enc "none"
        .byte 0
        .endm

st_stripe  .byte ST_CRED, ST_CORANGE, ST_CYELLOW, ST_CGREEN, ST_CCYAN, ST_CLBLUE, 4, ST_CLRED

st_s_title  #st_str 1, 12, ST_CYELLOW, "C 6 4 H O V E R"
st_s_labels #st_str 4, ST_LABEL, ST_CLBLUE, "VIDEO MODE:"
st_s_l3     #st_str 5, ST_LABEL, ST_CLBLUE, "SYSTEM:"
st_s_l4     #st_str 6, ST_LABEL, ST_CLBLUE, "TURBO:"
st_s_l5     #st_str 7, ST_LABEL, ST_CLBLUE, "REU:"
st_s_help   #st_str 9, ST_LABEL, ST_CORANGE, "CONTROLS"
st_s_help2  #st_str 10, ST_LABEL, ST_CLGREY, "Stick, WASD  turn and tilt"
st_s_help3  #st_str 11, ST_LABEL, ST_CLGREY, "Fire, =      engine, up"
st_s_help4  #st_str 12, ST_LABEL, ST_CLGREY, "Fire2,RETURN guns"
st_s_help5  #st_str 14, ST_LABEL, ST_CGREY, "Visit all nine pads: land gently"
st_s_help6  #st_str 15, ST_LABEL, ST_CGREY, "and level. A pad refills the tank."
st_s_pal    #st_str 4, ST_VALUE, ST_CLGREEN, "PAL"
st_s_ntsc   #st_str 4, ST_VALUE, ST_CLGREEN, "NTSC"
st_s_other  #st_str 4, ST_VALUE, ST_CLRED, "not PAL or NTSC"
st_s_nomodel #st_str 5, ST_VALUE, ST_CGREY, "unknown"
st_s_noif   #st_str 5, ST_VALUE, ST_CGREY, "unknown (no Cmd Interface)"
st_s_tcheck #st_str 6, ST_VALUE, ST_CGREY, "waiting..."
st_s_wait   #st_str 24, 13, ST_CGREY, "Please wait..."
st_s_t64    #st_str 6, ST_VALUE, ST_CLGREEN, "Enabled (64 MHz)"
st_s_t48    #st_str 6, ST_VALUE, ST_CLRED, "Enabled (48 MHz)"
st_s_toff   #st_str 6, ST_VALUE, ST_CLRED, "NOT ENABLED"
st_s_reuyes #st_str 7, ST_VALUE, ST_CLGREEN, "Enabled"
st_s_reuno  #st_str 7, ST_VALUE, ST_CLRED, "NOT FOUND"
st_s_video  #st_str ST_NEXT, ST_LABEL, ST_CYELLOW, "Set System Mode to PAL or NTSC."
st_s_need64 #st_str ST_NEXT, ST_LABEL, ST_CYELLOW, "64 MHz needed (Ultimate 64-II)."
st_s_fix_t1 #st_str ST_NEXT, ST_LABEL, ST_CYELLOW, "Menu, U64 Specific Settings:"
st_s_fix_t2 #st_str ST_NEXT, ST_LABEL, ST_CWHITE, " Turbo Control: U64 Turbo Registers"
st_s_fix_t3 #st_str ST_NEXT, ST_LABEL, ST_CGREY, " (64 MHz needs an Ultimate 64-II)"
st_s_fix_r1 #st_str ST_NEXT, ST_LABEL, ST_CYELLOW, "Menu, C64 and Cartridge Settings:"
st_s_fix_r2 #st_str ST_NEXT, ST_LABEL, ST_CWHITE, " RAM Expansion Unit: Enabled"
st_s_fix_r3 #st_str ST_NEXT, ST_LABEL, ST_CGREY, " (the world is kept there)"
st_s_start  #st_str 24, 4, ST_CLGREEN, "SPACE or fire to play, F1: demo"
st_s_start2 #st_str 22, 5, ST_CGREY, "F3: scores (demo after 10 s)"
st_s_retry  #st_str 24, 7, ST_CYELLOW, "Press SPACE to check again"

st_go      .byte 0
st_idle    .byte 0         ; turns of the wait loop without a key
st_video   .byte 0
st_turbo   .byte 0
st_reu     .byte 0
st_missing .byte 0
st_mrow    .byte 0
st_colour  .byte 0
st_shown   .byte 0         ; lines of the check list shown; 5: with the verdict
st_line    .byte 0
st_beat    .byte 0
st_found   .byte 0         ; the last speed measurement
st_patience .byte 0
st_maxline .byte 0
st_rbyte   .byte 0
st_rwant   .byte 0
st_mask    .byte 0
st_count   .byte 0, 0, 0
st_namelen .byte 0
st_name    .fill 24, 0

; ------------------------------------------------------------ NTSC: the display's waits
; A line is 2 * 63 cycles longer: every wait of engine.asm that holds a line's length takes that
; many turns of its 7 cycle loop more (longdelay: a third in each of its three loops).
set_timing
        lda ntsc
        beq +
        .for at in (lk1.a, lk1.b, lk1.c, lk2.a, lk2.b, lk2.c, lk3.a, lk3.b, lk3.c, lkx.a, lkx.b, lkx.c)
        lda at + 1              ; the operand of the loop's ldx
        clc
        adc #126 / 3 / 7
        sta at + 1
        .next
        lda line_wait + 1
        clc
        adc #126 / 7
        sta line_wait + 1
+       rts
