; span fill between the left and right tables
; fill rows ymin .. ymax-1, pixels left .. right-1

; one line of an edge byte: the pattern under the mask in \2
edgeline .macro
        lda (\1),y
        eor pat
        and \2
        eor (\1),y
        sta (\1),y
        .endm

; both lines of column \2 under the mask in \1; keeps X
edgebyte .macro
        ldy \2
        cpy #32
        lda colofs,y
        tay
        bcs high
        #edgeline p0, \1
        #edgeline p1, \1
        jmp done
high    #edgeline p2, \1
        #edgeline p3, \1
done
        .endm

fill    ldy level
        lda pat_even,y
        sta pat0
        lda pat_odd,y
        sta pat0+1
        ldx ymin
frow    ldy left,x
        tya
        cmp right,x
        bcc +
        jmp fnext
+       lda xlm,y
        sta lm
        lda xcl,y
        sta cl
        ldy right,x
        lda xrm,y
        sta rm
        lda xcr,y
        sta cr
.if COLOR
        txa                     ; widen the column range of this character row
        lsr a
        lsr a
        tay
        lda cl
        cmp rowmin,y
        bcs +
        sta rowmin,y
+       lda cr
        cmp rowmax,y
        bcc +
        sta rowmax,y
+
.fi
        lda rowlo,x             ; always even, so +1 never carries
        sta p0
        sta p2
        ora #1
        sta p1
        sta p3
        lda rowhi,x
        clc
        adc backhi
        sta p0+1
        sta p1+1
        adc #1
        sta p2+1
        sta p3+1
        txa
        and #1
        tay
        lda pat0,y
        sta pat
fedge   lda cl
        cmp cr
        bne fmulti
        lda lm
        and rm
        sta lm
        #edgebyte lm, cl
        jmp fnext
fmulti  #edgebyte lm, cl
        #edgebyte rm, cr
ffull   ldy cl                  ; full bytes cl+1 .. cr-1
        iny
        cpy cr
        beq fnext
        sty first
        ldy cr
        lda chain_lo,y          ; offset in the chain, which starts a page
        sta chend
        tay
        lda #$60                ; plant an rts where the run ends
        sta chain,y
        ldy first
        lda chain_lo,y
        sta chjsr+1             ; the high byte never changes
        lda pat
chjsr   jsr chain
        ldy chend
        lda #$a0                ; ldy #
        sta chain,y
fnext   inx
        cpx ymax
        beq +
        jmp frow
+       rts

; unrolled full byte stores, 6 bytes per column, A = pattern
        .align 256
chain
        .for c in range(40)
        ldy #<(c*8)
        .if c < 32
        sta (p0),y
        sta (p1),y
        .else
        sta (p2),y
        sta (p3),y
        .fi
        .next
chain_end
        rts
        .cerror chain_end - chain != 240, "chain entry size changed"

chain_lo .byte <(range(40)*6)

left    .fill 101
right   .fill 101
