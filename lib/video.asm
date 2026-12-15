; interrupt stub, VIC setup, buffer flip and clear
rtionly rti

; ------------------------------------------------------------ video
.if !TEST
; show the buffer just drawn, below the visible area
wait_flip
.if COUNTER
        lda nosync
        bne wf_go
wf_next lda vbl                 ; the raster interrupt fires at line 251
-       cmp vbl
        beq -
        lda vbl                 ; flip at line 251 of the pskip-th video frame since the last flip
        sec
        sbc lastvbl
        cmp pskip
        bcc wf_next
wf_go
.elsif FLY
        lda vbl                 ; the multiplexer interrupt at line 251 counts it (mux.asm)
-       cmp vbl
        beq -
.else
        lda #251
-       cmp $d012
        bne -
.fi
        lda $dd00
        and #$fc                ; %00 = bank 3 (buffer B)
        bit backhi
        bmi +
        ora #$02                ; %10 = bank 1 (buffer A)
+       sta $dd00
.if COUNTER
        lda vbl                 ; video frames since the last flip: the physics steps (nsteps).
        sec                     ; 1 to 4 in sync; 0 when a picture is ready before the next
        sbc lastvbl             ; video frame (no sync: the physics keeps its 50 or 60 ticks a second)
        cmp #5
        bcc +
        lda #4
+
.if FLY
        sta nsteps
.fi
        lda vbl
        sta lastvbl
.fi
        rts

vic_init
        lda #0
        sta $d011               ; blank during setup
        sta $d020
        sta $d021
        tax
-       lda #$bf                ; %01 dark grey, %10 light grey
        sta $4000,x
        sta $4100,x
        sta $4200,x
        sta $4300,x
        sta $c000,x
        sta $c100,x
        sta $c200,x
        sta $c300,x
        lda #$01                ; %11 white
        sta $d800,x
        sta $d900,x
        sta $da00,x
        sta $db00,x
        inx
        bne -
        jsr clear_a
        jsr clear_b
        lda $dd02
        ora #$03
        sta $dd02
        lda $dd00
        and #$fc                ; show buffer B while A is drawn
        sta $dd00
        lda #$08                ; screen at +$0000, bitmap at +$2000
        sta $d018
        lda #$18                ; multicolor, 40 columns
        sta $d016
        lda #$3b                ; bitmap mode, display on
        sta $d011
        rts
.fi

; ------------------------------------------------------------ clear
clearbuf .macro
        lda #0
        tax
-
        .for i in range(32)
        sta \1 + i*250,x
        .next
        inx
        cpx #250
        bne -
        rts
        .endm

clear_back
        bit backhi
        bmi clear_b
clear_a #clearbuf $6000
clear_b #clearbuf $e000

