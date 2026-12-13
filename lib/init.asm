; BASIC stub and machine setup, entry at $080d
; ------------------------------------------------------------ BASIC stub
        * = $0801
        .word (+), 10
        .byte $9e
        .text "2061"
        .byte 0
+       .word 0

start   sei
        .cerror start != $080d, "entry point moved"
        cld
        ldx #$ff
        txs
        lda #$35                ; all RAM except I/O
        sta $01
        lda #$7f                ; no CIA interrupts
        sta $dc0d
        sta $dd0d
        lda $dc0d
        lda $dd0d
        lda #0
        sta $d01a
        lda #<rtionly
        sta $fffa
        sta $fffe
        lda #>rtionly
        sta $fffb
        sta $ffff
.if !TEST
        jsr vic_init
.if TURBO != 0
        lda #TURBO              ; ignored on a stock C64
        sta $d031
        lda #1                  ; "TurboEnable Bit" mode: turbo on
        sta $d030               ; (on a C128 this would select 2 MHz)
.fi
.fi
        lda #$60
        sta backhi
        lda #0
        sta framecnt
.if COUNTER
        jsr fps_init
.fi
