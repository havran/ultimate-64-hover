; multiply, accumulate and dot product
; signed 8x8: A * Y -> prod; keeps X
smul    sta sm_a
        sty sm_b
        eor sm_b
        sta sm_sign
        lda sm_b
        bpl +
        eor #$ff
        clc
        adc #1
+       tay
        lda sm_a
        bpl +
        eor #$ff
        clc
        adc #1
+       jsr umul
        bit sm_sign
        bpl +
        sec
        lda #0
        sbc prod
        sta prod
        lda #0
        sbc prod+1
        sta prod+1
+       rts

; unsigned A * Y -> prod by quarter squares: f(a+y) - f(y-a); keeps X
umul    sta um1+1
        sta um3+1
        eor #$ff
        sta um2+1
        sta um4+1
        sec
um1     lda sqlo,y
um2     sbc negsqlo,y
        sta prod
um3     lda sqhi,y
um4     sbc negsqhi,y
        sta prod+1
        rts

acc_load
        lda prod
        sta acc
        lda prod+1
        sta acc+1
        rts

acc_add lda acc
        clc
        adc prod
        sta acc
        lda acc+1
        adc prod+1
        sta acc+1
        rts

; A = low byte of (acc >> 7)
shift7  lda acc
        asl a
        lda acc+1
        rol a
        rts

        .weak
DOT3    = 1                     ; a program that does not call dot3 sets this to 0 and saves its bytes
        .endweak
        .if DOT3
; (mat[x], mat[x+dstep], mat[x+2*dstep]) . vec >> 7 -> A
dot3    lda mat,x
        ldy vec
        jsr smul
        jsr acc_load
        txa
        clc
        adc dstep
        tax
        lda mat,x
        ldy vec+1
        jsr smul
        jsr acc_add
        txa
        clc
        adc dstep
        tax
        lda mat,x
        ldy vec+2
        jsr smul
        jsr acc_add
        jmp shift7
        .endif

