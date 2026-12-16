; Polygons of 3 or 4 vertices straight into the span lists of engine.asm: both sides are walked at
; once and each row's span is appended as it comes, with no tables of left and right ends between.
; Spec: spans_of() in mega/ref_land.py.
;
;   tri_face    face_index[0 .. 3] are the vertices, clockwise on screen (a triangle:
;               face_index[3] = face_index[2]), tpat the pattern's number
;   tri_draw    the same with the vertices already in vxl .. vyh
;
; Most polygons lie wholly on the picture: for them fsegment walks the ring with no clamping, no
; rows above the screen and table slopes only; an edge the table lacks hands over to segment.
;
; x of a side has 24 bits, x * 128 + 64 at its top: the middle byte is the byte column (x / 2),
; bit 7 of the low byte the odd pixel. A polygon that stays on the screen is walked in 16 bits;
; one that sticks out in 24, each end clamped to the screen.

QW      = 64            ; slopes of short edges come from a table: floor(dx * 128 / dy)
QH      = 32            ; for dx < QW and dy < QH; low bytes at QTAB, high bytes 2 KB above

vxl     = $80           ; 4 bytes each: the vertices, in the ring's order
vxh     = $84
vyl     = $88
vyh     = $8c
ri      = $90           ; the vertex the right side ends at, then the left
li      = $91
rend    = $92           ; the row its edge ends before
lend    = $93
row     = $94
ybot    = $95
xl      = $96           ; 3 bytes: left side's x
sl      = $99           ; 3 bytes: its step a row
xr      = $9c
tclip   = $9f           ; 1: the polygon sticks out of the screen
tbot    = $ce           ; the bottom vertex
sr      = $24           ; 3 bytes
tdy     = $27           ; 2 bytes
tdx     = $29           ; 2 bytes
tq     = $2b           ; 3 bytes: the slope being computed
tpat    = $31
cla     = $32           ; clamped ends of a clipped row
clo     = $33
cra     = $34
cro     = $35
em      = $36           ; 2 bytes: rows of an edge above the screen
erem    = $38           ; 2 bytes
esgn    = $3a
emul    = $72           ; 3 bytes

qtabinit .macro                 ; the table is built once: the program places the code
qtab_init
        ldx #1                  ; x = dy
qrow    stx tdy
        lda qrowlo,x
        sta qlput+1
        sta qhput+1
        lda qrowhi,x
        sta qlput+2
        ora #>(QW * QH)
        sta qhput+2
        lda #0
        sta tq                 ; quotient
        sta tq+1
        sta erem                ; remainder
        tay                     ; y = dx
qcol    lda tq
qlput   sta QTAB,y              ; patched
        lda tq+1
qhput   sta QTAB,y              ; patched
        lda erem                ; next dx: add 128 / dy and its remainder
        clc
        adc qstep_r,x
        cmp tdy
        bcc +
        sbc tdy                 ; carry stays set: one more in the quotient
+       sta erem
        lda tq
        adc qstep_lo,x
        sta tq
        lda tq+1
        adc #0
        sta tq+1
        iny
        cpy #QW
        bne qcol
        inx
        cpx #QH
        bne qrow
        rts
        .endm

; ------------------------------------------------------------ a polygon
tri_face
        .for k = 0, k < 4, k += 1
        ldy face_index + k
        lda scrxlo,y
        sta vxl + k
        lda scrxhi,y
        sta vxh + k
        lda scrylo,y
        sta vyl + k
        lda scryhi,y
        sta vyh + k
        .next

tri_draw
        ldx #0                  ; X = the top vertex, Y = the bottom one
        ldy #0
        .for k = 1, k < 4, k += 1
        lda vyl + k
        cmp vyl,x
        lda vyh + k
        sbc vyh,x
        bpl +
        ldx #k
+       lda vyl,y
        cmp vyl + k
        lda vyh,y
        sbc vyh + k
        bpl +
        ldy #k
+
        .next
        stx ri
        stx li
        lda vyh,x               ; first row: the top, not above CLIPTOP
        bmi top0
        bne tnone
        lda vyl,x
        cmp #CLIPBOT
        bcc +
tnone   rts
+       cmp #CLIPTOP
        bcs toprow
top0    lda #CLIPTOP
toprow  sta row
        lda vyh,y               ; the row after the last one
        bmi tnone
        bne botmax
        lda vyl,y
        cmp #CLIPBOT
        bcc botrow
botmax  lda #CLIPBOT
botrow  sta ybot
        lda row
        cmp ybot
        bcs tnone
        sty tbot
        ; does it stay on the screen?
        ldx #3
xc      lda vxh,x
        beq xok
        bmi xout
        cmp #1
        bne xout
        lda vxl,x
        cmp #<SCRW + 1
        bcs xout
xok     dex
        bpl xc
        lda #0
        beq setclip
        ; nothing if all of it is left of the screen, or right of it
xout    ldx #3
-       lda vxh,x
        bmi +
        ora vxl,x
        bne xrtest
+       dex
        bpl -
        rts
xrtest  ldx #3
-       lda vxh,x
        bmi doclip
        beq doclip
        cmp #1
        bne +
        lda vxl,x
        cmp #<SCRW
        bcc doclip
+       dex
        bpl -
        rts
doclip  lda #1
setclip sta tclip
        lda tpat
        sta ipat + 1
        sta cpat + 1
        lda row
        clc
        adc #BUF
        sta p0 + 1
        lda #0
        sta p0
        sta rend                ; both sides have to load their first edge
        sta lend
        ; wholly on the picture: no corner above it, below it or beside it
        lda tclip
        bne slow
        ldx ri
        lda vyh,x
        bne slow
        lda vyl,x
        cmp #CLIPTOP
        bcc slow
        ldy tbot
        lda vyh,y
        bne slow
        lda vyl,y
        cmp #CLIPBOT + 1
        bcs slow
        lda #<fsegment
        sta segto + 1
        lda #>fsegment
        sta segto + 2
        jmp fsegment
slow    lda #<segment
        sta segto + 1
        lda #>segment
        sta segto + 2

; one bit of A / tdy (A = remainder < tdy), shifted into tq
fracbit .macro
        asl a
        bcs over                ; 9 bit remainder
        cmp tdy
        bcc shift
        sbc tdy                 ; no borrow: carry stays set
        bcs shift
over    sbc tdy
        sec
shift   rol tq
        .endm

; an edge: from vertex Y down to vertex X, x at row `row' to \1, its slope to \2
edgem   .macro
        sec
        lda vyl,x
        sbc vyl,y
        sta tdy
        lda vyh,x
        sbc vyh,y
        sta tdy+1
        sec
        lda vxl,x
        sbc vxl,y
        sta tdx
        lda vxh,x
        sbc vxh,y
        sta tdx+1
        sta esgn
        bpl +
        sec
        lda #0
        sbc tdx
        sta tdx
        lda #0
        sbc tdx+1
        sta tdx+1
+       lda tdy+1
        ora tdx+1
        beq +
        jmp gen
+       ldx tdy
        cpx #QH
        bcs div8
        lda tdx
        cmp #QW
        bcs div8
        ora qrowlo,x
        sta qlget+1
        sta qhget+1
        lda qrowhi,x
        sta qlget+2
        ora #>(QW * QH)
        sta qhget+2
qlget   lda QTAB                ; patched
        sta tq
qhget   lda QTAB                ; patched
        sta tq+1
        lda #0
        sta tq+2
        jmp signed

; |dx| and dy below 256: (dx / dy) * 128 and seven bits of the fraction
div8    ldx #0
        stx tq+2
        stx tq+1
        lda tdx
        cmp tdy
        bcs bigq
        stx tq
        .for i = 0, i < 7, i += 1
        #fracbit
        .next
        jmp signed
bigq    sta tq
        lda #0
        ldx #8                  ; the integer part
-       asl tq
        rol a
        bcs +                   ; remainder above 255
        cmp tdy
        bcc ++
+       sbc tdy
        inc tq
+       dex
        bne -
        ldx tq
        stx emul                ; the integer part
        ldx #0
        stx tq
        .for i = 0, i < 7, i += 1
        #fracbit
        .next
        lda emul
        lsr a
        sta tq+1
        bcc signed
        lda tq
        ora #$80
        sta tq
        jmp signed

gen     lda tdx+1               ; dividend |dx| * 128, divisor 16 bit
        lsr a
        sta tq+2
        lda tdx
        ror a
        sta tq+1
        lda #0
        ror a
        sta tq
        sty emul+1
        lda #0
        sta erem
        sta erem+1
        ldx #24
dloop   asl tq
        rol tq+1
        rol tq+2
        rol erem
        rol erem+1
        sec
        lda erem
        sbc tdy
        tay
        lda erem+1
        sbc tdy+1
        bcc +
        sta erem+1
        sty erem
        inc tq
+       dex
        bne dloop
        ldy emul+1

signed  bit esgn                ; the slope, with its sign, to the side
        bpl splus
        sec
        lda #0
        sbc tq
        sta \2
        lda #0
        sbc tq+1
        sta \2 + 1
        lda #0
        sbc tq+2
        sta \2 + 2
        jmp sdone
splus   lda tq
        sta \2
        lda tq+1
        sta \2 + 1
        lda tq+2
        sta \2 + 2
        ; x of the top vertex * 128 + 64
sdone   lda vxh,y
        cmp #$80
        ror a
        sta \1 + 2
        lda vxl,y
        ror a
        sta \1 + 1
        lda #$80
        ror a
        sta \1
        ; rows of it above the screen: x += slope * (row - y)
        sec
        lda row
        sbc vyl,y
        sta em
        lda #0
        sbc vyh,y
        sta em+1
        ora em
        beq edone
        lda \2
        sta emul
        lda \2 + 1
        sta emul+1
        lda \2 + 2
        sta emul+2
mloop   lsr em+1
        ror em
        bcc +
        clc
        lda \1
        adc emul
        sta \1
        lda \1 + 1
        adc emul+1
        sta \1 + 1
        lda \1 + 2
        adc emul+2
        sta \1 + 2
+       asl emul
        rol emul+1
        rol emul+2
        lda em
        ora em+1
        bne mloop
edone
        .endm

; load the next edge of a side that has none for this row
sidenext .macro                 ; \1 ri or li, \2 rend or lend, \3 1 or 3, \4 xr or xl, \5 sr or sl
        ldx row
        cpx \2
        bcs next
        jmp done
next    ldy \1                  ; Y = the edge's top vertex
        tya
        clc
        adc #\3
        and #3
        tax                     ; X = its bottom vertex
        sta \1
        lda vyh,x               ; the row it ends before, on the screen
        bmi none
        bne most
        lda vyl,x
        cmp #CLIPBOT
        bcc set
most    lda #CLIPBOT
        bne set
none    lda #0
set     cmp row
        beq next                ; it ends at or above this row
        bcc next
        sta \2
        #edgem \4, \5
done
        .endm

segment #sidenext ri, rend, 1, xr, sr
        #sidenext li, lend, 3, xl, sl
        lda rend                ; rows up to the nearest end
        cmp lend
        bcc +
        lda lend
+       cmp ybot
        bcc +
        lda ybot
+       ldx row
        ldy tclip
        bne +
        sta iend + 1
        jmp irow
+       sta cend + 1
        jmp crow
segdone stx row
        cpx ybot
        bcs +
segto   jmp segment             ; patched: fsegment or segment
+       rts

; an edge of a polygon on the picture: from vertex Y (its top, at this row) down to vertex X;
; x at the top to \1, the slope to \2 (two bytes: irow needs no more). Not in the table: to \3.
fedge   .macro
        sec
        lda vxl,x
        sbc vxl,y
        sta tdx
        lda vxh,x
        sbc vxh,y
        sta esgn
        beq fpos
        cmp #$ff
        bne fback
        sec
        lda #0
        sbc tdx
        sta tdx
        beq fback               ; 256 to the left
fpos    lda tdx
        cmp #QW
        bcs fback
        sec
        lda vyl,x
        sbc vyl,y
        cmp #QH
        bcs fback
        tax
        lda tdx
        ora qrowlo,x
        sta flo + 1
        sta fhi + 1
        lda qrowhi,x
        sta flo + 2
        ora #>(QW * QH)
        sta fhi + 2
        lda vxh,y               ; x * 128 + 64
        lsr a
        lda vxl,y
        ror a
        sta \1 + 1
        lda #$80
        ror a
        sta \1
        lda esgn
        bne fneg
flo     lda QTAB                ; patched
        sta \2
fhi     lda QTAB                ; patched
        sta \2 + 1
        jmp fdone
fback   jmp \3
fneg    lda flo + 1
        sta nlo + 1
        sta nhi + 1
        lda flo + 2
        sta nlo + 2
        lda fhi + 2
        sta nhi + 2
        sec
        lda #0
nlo     sbc QTAB                ; patched
        sta \2
        lda #0
nhi     sbc QTAB                ; patched
        sta \2 + 1
fdone
        .endm

fsegment
        ldx row
        cpx rend
        bcs frnext
        jmp fleft
frnext  ldy ri
        ldx nextr,y
        stx ri
        lda vyl,x
        cmp row
        beq frnext              ; it ends at or above this row
        bcc frnext
        sta rend
        #fedge xr, sr, rback
fleft   ldx row
        cpx lend
        bcs flnext
        jmp frows
flnext  ldy li
        ldx nextl,y
        stx li
        lda vyl,x
        cmp row
        beq flnext
        bcc flnext
        sta lend
        #fedge xl, sl, lback
frows   lda rend                ; rows up to the nearest end
        cmp lend
        bcc +
        lda lend
+       cmp ybot
        bcc +
        lda ybot
+       ldx row
        sta iend + 1
        jmp irow

rback   sty ri                  ; take the edge again, the general way
        lda row
        sta rend
        jmp slow
lback   sty li
        lda row
        sta lend
        jmp slow

nextr   .byte 1, 2, 3, 0
nextl   .byte 3, 0, 1, 2

; ------------------------------------------------------------ rows on the screen
irow    lda xl+1
        cmp xr+1
        bcs ispec
iemit   ldy cnt,x               ; X = the row, A = the left column
        beq inext               ; the list is full
        sta (p0),y
        iny
        lda xr+1
        sta (p0),y
        iny
        lda xr
        asl a
        lda xl
        ror a                   ; bit 7 = right end odd, bit 6 = left end odd
        and #$c0
ipat    ora #0                  ; patched: the pattern
        sta (p0),y
        iny
        tya
        sta cnt,x
inext   clc
        lda xl
        adc sl
        sta xl
        lda xl+1
        adc sl+1
        sta xl+1
        clc
        lda xr
        adc sr
        sta xr
        lda xr+1
        adc sr+1
        sta xr+1
        inc p0+1
        inx
iend    cpx #0                  ; patched
        bne irow
        jmp segdone
ispec   bne inext               ; left of the right end: nothing
        bit xr                  ; in one column: only the left pixel, if the ends are even, odd
        bpl inext
        bit xl
        bmi inext
        bcs iemit               ; (carry from the compare)

; the ends of a row that sticks out
cl0     lda #0
        sta cla
        sta clo
        beq cright
clmax   lda #160
        sta cla
        lda #0
        sta clo
        beq cright
cr0     lda #0
        sta cra
        sta cro
        beq ctest
crmax   lda #160
        sta cra
        lda #0
        sta cro
        beq ctest

; ------------------------------------------------------------ rows that may stick out
crow    lda xl+2
        bmi cl0
        bne clmax
        lda xl+1
        cmp #160
        bcs clmax
        sta cla
        lda xl
        sta clo
cright  lda xr+2
        bmi cr0
        bne crmax
        lda xr+1
        cmp #160
        bcs crmax
        sta cra
        lda xr
        sta cro
ctest   lda cla
        cmp cra
        bcc cemit
        bne cnext
        bit cro
        bpl cnext
        bit clo
        bmi cnext
cemit   ldy cnt,x
        beq cnext
        lda cla
        sta (p0),y
        iny
        lda cra
        sta (p0),y
        iny
        lda cro
        asl a
        lda clo
        ror a
        and #$c0
cpat    ora #0                  ; patched: the pattern
        sta (p0),y
        iny
        tya
        sta cnt,x
cnext   clc
        lda xl
        adc sl
        sta xl
        lda xl+1
        adc sl+1
        sta xl+1
        lda xl+2
        adc sl+2
        sta xl+2
        clc
        lda xr
        adc sr
        sta xr
        lda xr+1
        adc sr+1
        sta xr+1
        lda xr+2
        adc sr+2
        sta xr+2
        inc p0+1
        inx
cend    cpx #0                  ; patched
        beq +
        jmp crow
+       jmp segdone
