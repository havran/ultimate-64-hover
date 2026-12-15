; The start screen of the flying build (BOOT=1): a text screen like a BIOS that says what
; machine this is and whether the turbo works. ref/lander_boot.py is the spec for the
; text and the decisions; boot_report is tested in py65 (run_boot_test.py), the timing
; measurement can only be tried on the machine.
;
; boot_screen   (not TEST) sets up bank 0 text mode, measures the CPU clock twice with
;               CIA 2 timer A (turbo off, turbo on), prints the report, waits for fire,
;               SPACE, or about four seconds, and returns; vic_init takes over after it
; boot_report   inputs b_pal, b_tb, b_tt, b_rb -> the whole text screen at $0400
; Needs TEST and TURBO to be defined; the VIC bank, colours and the keyboard are set here.

        .include "boot.inc"

bstr    = $f0           ; 2 bytes: text being printed
bdst    = $f2           ; 2 bytes: where on the screen
SCR     = $0400

; ------------------------------------------------------------ report
; text row \1 column \2 from the zero terminated string \3
put     .macro
        lda #<\3
        sta bstr
        lda #>\3
        sta bstr+1
        lda #<(SCR + (\1) * 40 + (\2))
        sta bdst
        lda #>(SCR + (\1) * 40 + (\2))
        sta bdst+1
        jsr bprint
        .endm

; the string of index b_mach/b_turbo/b_pal/b_regs from the tables \3, \4 at row \1, column \2
putx    .macro
        lda \3,x
        sta bstr
        lda \4,x
        sta bstr+1
        lda #<(SCR + (\1) * 40 + (\2))
        sta bdst
        lda #>(SCR + (\1) * 40 + (\2))
        sta bdst+1
        jsr bprint
        .endm

; carry set when the word at \1 is at least the constant \2
ge16    .macro
        lda \1
        cmp #<\2
        lda \1+1
        sbc #>\2
        .endm

boot_report
        lda #$20                ; clear the screen
        ldx #0
-       sta SCR,x
        sta SCR+$100,x
        sta SCR+$200,x
        sta SCR+$300,x
        inx
        bne -
        ; the clock in MHz * 10 with and without the turbo
        lda b_tb
        sta b_dvs
        lda b_tb+1
        sta b_dvs+1
        jsr b_mhz10
        lda b_dvd
        sta b_mb
        lda b_dvd+1
        sta b_mb+1
        lda b_tt
        sta b_dvs
        lda b_tt+1
        sta b_dvs+1
        jsr b_mhz10
        lda b_dvd
        sta b_mt
        lda b_dvd+1
        sta b_mt+1
        ; what is it
        lda #0
        sta b_regs
        lda b_rb
        cmp #$ff
        beq b_noregs
        inc b_regs
        lda b_mb                ; working: the clock with turbo is at least twice the one without
        asl a
        sta b_t2
        lda b_mb+1
        rol a
        sta b_t2+1
        lda b_mt
        cmp b_t2
        lda b_mt+1
        sbc b_t2+1
        bcs b_working
        lda #2                  ; M_NOTACTIVE
        sta b_mach
        lda #2                  ; T_NOTACTIVE
        sta b_turbo
        jmp b_decided
b_working
        lda #3                  ; T_OK
        sta b_turbo
        #ge16 b_mt, B_FAST64
        bcc +
        lda #5                  ; M_U64II
        sta b_mach
        jmp b_decided
+       #ge16 b_mt, B_FAST
        bcc +
        lda #4                  ; M_U64
        sta b_mach
        jmp b_decided
+       lda #3                  ; M_LOW
        sta b_mach
        jmp b_decided
b_noregs
        #ge16 b_mb, 15
        bcc +
        lda #1                  ; M_FIXED
        sta b_mach
        sta b_turbo             ; T_FIXED
        jmp b_decided
+       lda #0                  ; M_STOCK
        sta b_mach
        sta b_turbo             ; T_NONE
b_decided
        lda #0                  ; warning: slower than the "turbo 48" class
        sta b_warn
        #ge16 b_mt, B_FAST
        bcs +
        inc b_warn
+       lda #0                  ; hint: it might be an Ultimate with the wrong Turbo Control
        sta b_hint
        lda b_mach
        beq +                   ; M_STOCK
        cmp #2                  ; M_NOTACTIVE
        bne ++
+       inc b_hint
+
        ; the text
        #put 0, 0, bs_header
        #put 1, 0, bs_rule
        #put 3, 0, bs_lab0
        #put 4, 0, bs_lab1
        #put 5, 0, bs_lab2
        #put 6, 0, bs_lab3
        ldx b_pal
        #putx 3, B_VALCOL, bs_videolo, bs_videohi
        ldx b_regs
        #putx 5, B_VALCOL, bs_regslo, bs_regshi
        lda b_mb
        sta b_val
        lda b_mb+1
        sta b_val+1
        lda #<(SCR + 4 * 40 + B_VALCOL)
        sta bdst
        lda #>(SCR + 4 * 40 + B_VALCOL)
        sta bdst+1
        jsr b_number
        lda b_mt
        sta b_val
        lda b_mt+1
        sta b_val+1
        lda #<(SCR + 6 * 40 + B_VALCOL)
        sta bdst
        lda #>(SCR + 6 * 40 + B_VALCOL)
        sta bdst+1
        jsr b_number
        #put B_MACHROW, 0, bs_machine
        ldx b_mach
        #putx B_MACHROW + 1, B_INDENT, bs_machlo, bs_machhi
        #put B_TURBOROW, 0, bs_turbo
        ldx b_turbo
        #putx B_TURBOROW + 1, B_INDENT, bs_turbolo, bs_turbohi
        lda b_hint
        beq +
        #put B_HINTROW, 0, bs_hint
        #put B_HINTROW + 1, 0, bs_hint2
+       lda b_warn
        beq +
        #put B_WARNROW, 0, bs_warn
+       #put B_STARTROW, 0, bs_start
        #put B_NOTEROW, 0, bs_note
        rts

; copy the zero terminated string at (bstr) to (bdst)
bprint  ldy #0
-       lda (bstr),y
        beq +
        sta (bdst),y
        iny
        bne -
+       rts

; the value in b_val (0..999) as "i.f mhz" at (bdst), without leading zeros
b_number
        ldx #0                  ; integer part = value / 10
-       lda b_val
        sec
        sbc #10
        tay
        lda b_val+1
        sbc #0
        bcc +
        sta b_val+1
        sty b_val
        inx
        bne -
+       ldy #0                  ; X = integer part (0..99), b_val = the digit after the point
        stx b_t2
-       lda b_t2                ; tens
        cmp #10
        bcc +
        sbc #10
        sta b_t2
        iny
        bne -
+       sty b_t2+1              ; tens, b_t2 = ones
        ldy #0
        lda b_t2+1
        beq +
        ora #$30
        sta (bdst),y
        iny
+       lda b_t2
        ora #$30
        sta (bdst),y
        iny
        lda #$2e
        sta (bdst),y
        iny
        lda b_val
        ora #$30
        sta (bdst),y
        iny
        ldx #0
-       lda bs_mhz,x
        beq +
        sta (bdst),y
        iny
        inx
        bne -
+       rts

; MHz * 10 of a measurement: (K + ticks / 2) / ticks, at most 999. In: b_dvs = ticks,
; b_pal. Out: b_dvd (word).
b_mhz10 ldx b_pal
        lda bk_lo,x
        sta b_dvd
        lda bk_mid,x
        sta b_dvd+1
        lda bk_hi,x
        sta b_dvd+2
        lda b_dvs+1
        lsr a
        sta b_t2
        lda b_dvs
        ror a
        clc
        adc b_dvd
        sta b_dvd
        lda b_dvd+1
        adc b_t2
        sta b_dvd+1
        lda b_dvd+2
        adc #0
        sta b_dvd+2
        jsr b_div
        lda b_dvd+2
        bne b_clamp
        lda b_dvd+1
        cmp #3
        bcc +
        bne b_clamp
        lda b_dvd
        cmp #$e8
        bcc +
b_clamp lda #<999
        sta b_dvd
        lda #>999
        sta b_dvd+1
+       rts

; b_dvd (24 bit) / b_dvs (16 bit) -> b_dvd
b_div   lda #0
        sta b_rem
        sta b_rem+1
        sta b_rem+2
        ldx #24
-       asl b_dvd
        rol b_dvd+1
        rol b_dvd+2
        rol b_rem
        rol b_rem+1
        rol b_rem+2
        sec
        lda b_rem
        sbc b_dvs
        tay
        lda b_rem+1
        sbc b_dvs+1
        sta b_t2
        lda b_rem+2
        sbc #0
        bcc +
        sta b_rem+2
        lda b_t2
        sta b_rem+1
        sty b_rem
        inc b_dvd
+       dex
        bne -
        rts

b_pal   .byte 0                 ; inputs: 1 = PAL
b_tb    .word 0                 ; timer ticks of the measurement without the turbo
b_tt    .word 0                 ; ... with it
b_rb    .byte $ff               ; what $d031 read back after the turbo value was written
b_mb    .word 0
b_mt    .word 0
b_regs  .byte 0
b_mach  .byte 0
b_turbo .byte 0
b_warn  .byte 0
b_hint  .byte 0
b_dvd   .byte 0, 0, 0
b_dvs   .word 0
b_rem   .byte 0, 0, 0
b_t2    .word 0
b_val   .word 0
b_go    .byte 0                 ; a 1 written here (the REST API, tests) ends the start screen
b_tn    .word 0
b_frames .byte 0
b_tries .byte 0

bs_videolo .byte <bs_video0, <bs_video1
bs_videohi .byte >bs_video0, >bs_video1
bs_regslo  .byte <bs_regs0, <bs_regs1
bs_regshi  .byte >bs_regs0, >bs_regs1
bs_machlo  .byte <bs_mach0, <bs_mach1, <bs_mach2, <bs_mach3, <bs_mach4, <bs_mach5
bs_machhi  .byte >bs_mach0, >bs_mach1, >bs_mach2, >bs_mach3, >bs_mach4, >bs_mach5
bs_turbolo .byte <bs_turbo0, <bs_turbo1, <bs_turbo2, <bs_turbo3
bs_turbohi .byte >bs_turbo0, >bs_turbo1, >bs_turbo2, >bs_turbo3

.if !TEST
; ------------------------------------------------------------ the screen
; The Ultimate keeps the CPU at 1 MHz for the first seconds after a reset (measured: about
; 2.8 s, then the turbo set earlier takes effect), so while the machine looks like
; "registers answer but no speedup" the turbo is measured again every half second.
boot_screen
        lda #$0b                ; display off: no badlines, and the measurement is clean
        sta $d011
        lda #0
        sta $d015
        sta $d020
        sta $d021
        sta b_go
        lda $dd02
        ora #$03
        sta $dd02
        lda $dd00
        ora #$03                ; bank 0: screen $0400, the character ROM at $1000
        sta $dd00
        lda #$15
        sta $d018
        lda #$c8
        sta $d016
        ldx #0
-       lda #5                  ; green
        sta $d800,x
        sta $d900,x
        sta $da00,x
        sta $db00,x
        inx
        bne -
        ldx #39
        lda #1                  ; white title
-       sta $d800,x
        dex
        bpl -
        ; video standard from the highest raster line: $37 PAL, $06 NTSC (above 255)
b_video lda #0
        sta b_pal
-       bit $d011
        bmi -
-       bit $d011
        bpl -
-       ldx $d012
        bit $d011
        bpl +
        stx b_t2
        jmp -
+       lda b_t2
        cmp #$20
        bcc +
        inc b_pal
+
b_clock ; clock without the turbo
        lda #0
        sta $d030
        sta $d031
        jsr b_measure
        sta b_tb
        stx b_tb+1
        ; the turbo, as the game will set it
        lda #TURBO
        sta $d031
        lda $d031
        sta b_rb
        lda #1
        sta $d030
        jsr b_frame             ; give the machine a moment to change the speed
        jsr b_frame
        jsr b_measure
        sta b_tt
        stx b_tt+1
        jsr b_show
        lda #$ff                ; keyboard: port A drives the columns
        sta $dc02
        lda #0
        sta $dc03
        lda #$1b
        sta $d011               ; show it
        lda #0
        sta b_frames
        lda #12                 ; up to 12 more looks, about 6 s
        sta b_tries
bwait   jsr b_frame
        lda b_go
        bne bdone
        lda #$ff                ; the joystick in port 2: any direction or fire
        sta $dc00
        lda $dc00
        and #$1f
        cmp #$1f
        bne bdone
        lda #$7f                ; SPACE
        sta $dc00
        lda $dc01
        and #$10
        beq bdone
        lda b_tries             ; registers answer but no speedup (yet)?
        beq bwait
        lda b_mach
        cmp #2                  ; M_NOTACTIVE
        bne bwait
        inc b_frames
        lda b_frames
        cmp #25                 ; every half second
        bcc bwait
        lda #0
        sta b_frames
        dec b_tries
        lda #$0b
        sta $d011
        jsr b_measure
        sta b_tn
        stx b_tn+1
        lda #$1b
        sta $d011
        lda b_tn
        sta b_dvs
        lda b_tn+1
        sta b_dvs+1
        jsr b_mhz10
        lda b_dvd
        cmp b_mt
        bne +
        lda b_dvd+1
        cmp b_mt+1
        beq bwait               ; the same clock: nothing to show
+       lda b_tn
        sta b_tt
        lda b_tn+1
        sta b_tt+1
        jsr b_show
        jmp bwait
bdone   rts

; the report, and the warning row in yellow or green
b_show  jsr boot_report
        lda #5
        ldx b_warn
        beq +
        lda #7
+       ldx #39
-       sta $d800 + B_WARNROW * 40,x
        dex
        bpl -
        rts

; one video frame: wait for raster line 251 and then for the line after it
b_frame lda $d012
        cmp #251
        bne b_frame
-       lda $d012
        cmp #251
        beq -
        rts

; the timer ticks (the real 1 MHz) of a loop of known length: A = low, X = high byte
b_measure
        lda #$ff
        sta $dd04
        sta $dd05
        lda #$10                ; load the counter, stopped
        sta $dd0e
        ldx #0
        ldy #B_NLOOP
        lda #$01
        sta $dd0e               ; start
-       dex
        bne -
        dey
        bne -
        lda #0
        sta $dd0e               ; stop
        sec
        lda #$ff
        sbc $dd04
        pha
        lda #$ff
        sbc $dd05
        tax
        pla
        rts
.fi
