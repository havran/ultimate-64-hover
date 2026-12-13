; rotation matrix from the three angles in ang
; columns of Ry(b), each rotated about x by a and then about z by c
build_matrix
        ldy ang+1
        lda sintab,y
        sta mat+6               ; col2.x =  sin b
        eor #$ff
        clc
        adc #1
        sta mat+2               ; col0.z = -sin b
        tya
        clc
        adc #64
        tay
        lda sintab,y
        sta mat+0               ; col0.x = cos b
        sta mat+8               ; col2.z = cos b
        lda #0
        sta mat+1
        sta mat+3
        sta mat+5
        sta mat+7
        lda #127
        sta mat+4
        ldx #0
-       inx
        lda ang
        jsr rot2                ; (y, z)
        dex
        lda ang+2
        jsr rot2                ; (x, y)
        inx
        inx
        inx
        cpx #9
        bne -
        rts

; rotate (mat,x ; mat+1,x) by angle A; keeps X
rot2    tay
        lda sintab,y
        sta rs
        tya
        clc
        adc #64
        tay
        lda sintab,y
        sta rc
        lda mat,x
        ldy rc
        jsr smul
        jsr acc_load
        lda mat+1,x
        ldy rs
        jsr smul
        lda acc
        sec
        sbc prod
        sta acc
        lda acc+1
        sbc prod+1
        sta acc+1
        jsr shift7
        sta np
        lda mat,x
        ldy rs
        jsr smul
        jsr acc_load
        lda mat+1,x
        ldy rc
        jsr smul
        jsr acc_add
        jsr shift7
        sta mat+1,x
        lda np
        sta mat,x
        rts

