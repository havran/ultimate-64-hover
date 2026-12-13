; Vertex transform and face lighting of one ship.
;
; The matrix is constant for a whole ship, so each of its elements m is written into
; the operands of the table reads. With f(x) = x*x/4 and v stored as v ^ $80 in Y,
; m * v = f(m + v) - f(v - m), exact, no sign handling, about 26 cycles.

r0      = $c3           ; 2 bytes: running sum of a dot product
r1      = $c5           ; 2 bytes: next term

; product of the patched element and the biased value in Y -> \1 (16 bit)
term    .macro
        sec
sl      lda sqx_lo,y
dl      sbc sqx_lo,y
        sta \1
sh      lda sqx_hi,y
dh      sbc sqx_hi,y
        sta \1+1
        .endm

; dot product of three patched elements with (\1,x \2,x \3,x) -> A = sum >> 7
dotrow  .macro
        ldy \1,x
t0      #term r0
        ldy \2,x
t1      #term r1
        clc
        lda r0
        adc r1
        sta r0
        lda r0+1
        adc r1+1
        sta r0+1
        ldy \3,x
t2      #term r1
        clc
        lda r0
        adc r1
        tay                     ; low byte of the sum
        lda r0+1
        adc r1+1
        cpy #$80                ; carry = bit 7 of the low byte
        rol a
        .endm

; write the element \2 (signed byte) into the four table reads of term \1
patch   .macro
        lda \2
        eor #$80                ; sum table from m + 128
        sta \1.sl+1
        sta \1.sh+1
        lda #$80                ; difference table from 128 - m
        sec
        sbc \2
        sta \1.dl+1
        sta \1.dh+1
        ldy #0
        lda \2
        cmp #$80                ; m = -128 starts one page further
        bne +
        iny
+       tya
        clc
        adc #>sqx_lo
        sta \1.dl+2
        tya
        clc
        adc #>sqx_hi
        sta \1.dh+2
        .endm

transform
        jsr build_matrix
        ; light direction in model space
        lda #1
        sta dstep               ; walk matrix columns
        lda #LIGHT_X
        sta vec
        lda #LIGHT_Y
        sta vec+1
        lda #LIGHT_Z
        sta vec+2
        ldx #0
        jsr dot3
        sta mat+9
        ldx #3
        jsr dot3
        sta mat+10
        ldx #6
        jsr dot3
        sta mat+11
        ; matrix row i is mat+i, mat+3+i, mat+6+i
        #patch rowx.t0, mat+0
        #patch rowx.t1, mat+3
        #patch rowx.t2, mat+6
        #patch rowy.t0, mat+1
        #patch rowy.t1, mat+4
        #patch rowy.t2, mat+7
        #patch rowz.t0, mat+2
        #patch rowz.t1, mat+5
        #patch rowz.t2, mat+8
        #patch facerow.t0, mat+9
        #patch facerow.t1, mat+10
        #patch facerow.t2, mat+11
.if VIEWER
        lda nvm1
.else
        lda #NVERT-1
.fi
        sta vidx
vloop   ldx vidx
rowz    #dotrow model_bx, model_by, model_bz
        ldx #posz
        jsr offset16
        lda t16
        sta rptr
        lda t16+1
        clc
        adc #>recipz
        sta rptr+1
        ldy #0
        lda (rptr),y
        sta recipv
        ldx vidx
rowx    #dotrow model_bx, model_by, model_bz
        ldx #posx
        jsr offset16
        lda #SCR_CX
        jsr project
        ldx vidx
        lda t16
        sta scrxlo,x
        lda t16+1
        sta scrxhi,x
rowy    #dotrow model_bx, model_by, model_bz
        ldx #posy
        jsr offset16
        lda #SCR_CY
        jsr project
        ldx vidx
        lda t16
        sta scrylo,x
        lda t16+1
        sta scryhi,x
        dec vidx
        bmi +
        jmp vloop
+       rts

; normal of face X . light -> A
facedot
facerow #dotrow face_bnx, face_bny, face_bnz
        rts
