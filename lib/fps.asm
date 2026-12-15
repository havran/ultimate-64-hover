; frames per second counter in the top right corner: new frames shown during the
; last second. The second is counted in video frames by a raster interrupt at
; line 251, so it needs no timer and works at any CPU speed. SPACE toggles
; "no sync" mode: buffers flip as soon as a frame is ready (it tears).
.if COUNTER
fps_init
.if !TEST
        lda #0
        sta vbl
        sta rendered
        sta rendered+1
        sta fps
        sta fps+1
        sta maxline
        sta keyheld
        sta keyframe
        lda #FREERUN
        sta nosync
        lda #$ff                ; keyboard: port A drives the columns
        sta $dc02
        lda #0
        sta $dc03
        ; video standard from the highest raster line: $37 PAL, $06 NTSC (above 255)
-       bit $d011
        bmi -
-       bit $d011
        bpl -
-       ldx $d012
        bit $d011
        bpl +
        stx maxline
        jmp -
+       ldx #50
        lda maxline
        cmp #$20
        bcs +
        ldx #60
+       stx rate
        stx ticks
.if FLY
        lda #<mx_irq            ; the sprite multiplexer interrupt does the frame count as well
        sta $fffe
        lda #>mx_irq
        sta $ffff
.else
        lda #<fps_irq
        sta $fffe
        lda #>fps_irq
        sta $ffff
.fi
        lda #251
        sta $d012
        lda $d011
        and #$7f                ; raster compare bit 8 = 0
        sta $d011
        lda #$ff
        sta $d019
        lda #1
        sta $d01a
        cli
.fi
        rts

.if !TEST
fps_irq pha
        lda #1
        sta $d019
        jsr fps_vbl
        pla
        rti

; one video frame has passed (line 251): count it, and the second
fps_vbl inc vbl
        dec ticks
        bne +
        lda rate
        sta ticks
        lda rendered
        sta fps
        lda rendered+1
        sta fps+1
        lda #0
        sta rendered
        sta rendered+1
+       rts
.fi

; after every flip: count the frame and look at the SPACE key
frame_shown
        sei                     ; the interrupt reads both bytes
        inc rendered
        bne +
        inc rendered+1
+
.if !TEST
        cli
.fi
        lda vbl                 ; sample once per video frame: debounces the key
        cmp keyframe
        beq fsdone
        sta keyframe
.if FLY
        jsr fs_f1
.fi
        lda #$7f
        sta $dc00
        lda $dc01
        and #$10
        bne fsup
        lda keyheld
        bne fsdone
        lda #1
        sta keyheld
        eor nosync
        sta nosync
        rts
fsup    lda #0
        sta keyheld
fsdone  rts
.if FLY
; F1 toggles 25/30 and 50/60 pictures per second (skip 2 / 1); same debounce as SPACE
fs_f1   lda #$fe                ; port A bit 0 low, port B bit 4: F1 (SPACE is $7f and bit 4)
        sta $dc00
        lda $dc01
        and #$10
        bne fs_f1up
        lda f1held
        bne fs_f1x
        lda #1
        sta f1held
        lda pskip
        eor #3                  ; 1 <-> 2
        sta pskip
        rts
fs_f1up lda #0
        sta f1held
fs_f1x  rts
.fi

; one digit: X = glyph offset, \1 = byte offset of its column
fpsdigit .macro
        .for r in range(5)
        lda fpsfont+r,x
        .if r < 3
        ldy #(r+1)*2 + \1
        sta (p0),y
        iny
        sta (p0),y
        .else
        ldy #(r-3)*2 + \1
        sta (p1),y
        iny
        sta (p1),y
        .fi
        .next
        .endm

; draw fps (0..999) into the back buffer, columns 37-39, logical rows 1-5
fps_draw
        lda #$28                ; buffer + 37*8
        sta p0
        lda #$68                ; buffer + 320 + 37*8
        sta p1
        lda backhi
        clc
        adc #1
        sta p0+1
        adc #1
        sta p1+1
        lda fps                 ; min(fps, 999) -> digits
        sta acc
        lda fps+1
        sta acc+1
        lda acc
        cmp #<1000
        lda acc+1
        sbc #>1000
        bcc +
        lda #<999
        sta acc
        lda #>999
        sta acc+1
+       ldx #0                  ; hundreds
-       lda acc
        cmp #100
        lda acc+1
        sbc #0
        bcc +
        lda acc
        sec
        sbc #100
        sta acc
        lda acc+1
        sbc #0
        sta acc+1
        inx
        bne -
+       ldy #0                  ; tens
        lda acc
-       cmp #10
        bcc +
        sbc #10
        iny
        bne -
+       pha                     ; units
        tya
        pha                     ; tens
        stx vidx                ; hundreds
        txa                     ; leading zeros are blank
        bne +
        lda #10
+       jsr times5
        #fpsdigit 0
        pla
        bne +
        ldx vidx
        bne +
        lda #10
+       jsr times5
        #fpsdigit 8
        pla
        jsr times5
        #fpsdigit 16
        rts

times5  sta tmp
        asl a
        asl a
        clc
        adc tmp
        tax
        rts
.fi
.if COUNTER
pskip   .byte PICFRAMES              ; video frames per picture (the lander: 2, F1 toggles 1)
lastvbl .byte 0               ; vbl at the last flip
f1held  .byte 0
.fi
