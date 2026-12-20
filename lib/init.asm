; BASIC stub and machine setup, entry at $080d
        .weak
IMAGE   = 0             ; 1: the program keeps its image in the REU (land.asm)
        .endweak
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
.if IMAGE
        jmp cold_start          ; land.asm: the program to the REU, then start_rest, outside the resident code
.fi
start_rest .macro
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
.if BOOT                        ; only the flying Lander has a start screen
        lda #$2f                ; its code lives under BASIC: the CPU port direction as the KERNAL
        sta $00                 ; leaves it (the stub ROMs of the VICE checks do not)
        lda #$35
        sta $01
        jsr boot_screen
.fi
.if IMAGE
        #vic_regs
.else
        jsr vic_init
.fi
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
        .endm
.if !IMAGE
        #start_rest
.fi
