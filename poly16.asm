; Polygon with 3..8 vertices, clipped to the screen while walking the edges
; (rows 0 .. SCRBOT-1, SCRBOT = 100 unless the program sets it):
; the vertices are face_index[pfirst .. plimit-1], their 16 bit screen coordinates
; scrx/scry, the shade is level. Ends in lib/fill.asm.

        .weak
SCRBOT  = 100
SCRW    = 160           ; spans end at most here (255: the whole byte range)
QTAB    = $8000         ; the slope table, 4 KB
XBIG    = 0             ; 1: x is 16 bit (SCRW above 255), the tables' high bytes a page higher
        .endweak

draw_polyn
        ldy pfirst
        ldx face_index,y
        lda scrylo,x
        sta ymin16
        sta ymax16
        lda scryhi,x
        sta ymin16+1
        sta ymax16+1
        iny
yloop   ldx face_index,y
        lda scrylo,x
        cmp ymin16
        lda scryhi,x
        sbc ymin16+1
        bpl +
        lda scrylo,x
        sta ymin16
        lda scryhi,x
        sta ymin16+1
+       lda ymax16
        cmp scrylo,x
        lda ymax16+1
        sbc scryhi,x
        bpl +
        lda scrylo,x
        sta ymax16
        lda scryhi,x
        sta ymax16+1
+       iny
        cpy plimit
        bne yloop
        ; ymin = clamp(ymin16, 0, SCRBOT), ymax likewise
        lda ymin16
        ldx ymin16+1
        jsr clamp_row
        sta ymin
        lda ymax16
        ldx ymax16+1
        jsr clamp_row
        sta ymax
        lda ymin
        cmp ymax
        bcc +
        rts
+       lda pfirst
        sta vk
eloop   ldy vk
        ldx face_index,y
        lda scrxlo,x
        sta ex0
        lda scrxhi,x
        sta ex0+1
        lda scrylo,x
        sta ey0
        lda scryhi,x
        sta ey0+1
        iny
        cpy plimit
        bne +
        ldy pfirst
+       ldx face_index,y
        lda scrxlo,x
        sta ex1
        lda scrxhi,x
        sta ex1+1
        lda scrylo,x
        sta ey1
        lda scryhi,x
        sta ey1+1
        jsr edge16
        inc vk
        lda vk
        cmp plimit
        bne eloop
.if OCCLUDE
        jsr fill
        lda mk_on               ; drawn after the craft's tile row: note what it covers of the craft
        beq +
        jsr mark_cover
+
.if FLY
        lda sk_on               ; and of the shots whose tile row is behind
        beq +
        jmp shots_mark
.fi
+       rts
.else
        jmp fill
.fi

; Slopes of short edges come from a table: floor(dx * 256 / dy) for dx < QW and
; dy < QH, exactly what the division below gives. Low bytes at QTAB, high bytes
; 2 KB above, rows of QW bytes. Built once at start.
QW      = 64
QH      = 32

qtab_init
        ldx #1                  ; x = dy
qrow    stx dy16
        lda qrowlo,x
        sta qlput+1
        sta qhput+1
        lda qrowhi,x
        sta qlput+2
        ora #>(QW * QH)
        sta qhput+2
        lda #0
        sta dvd                 ; quotient
        sta dvd+1
        sta remd                ; remainder
        tay                     ; y = dx
qcol    lda dvd
qlput   sta QTAB,y              ; patched
        lda dvd+1
qhput   sta QTAB,y              ; patched
        lda remd                ; next dx: add 256 / dy and its remainder
        clc
        adc qstep_r,x
        cmp dy16
        bcc +
        sbc dy16                ; carry stays set: one more in the quotient
+       sta remd
        lda dvd
        adc qstep_lo,x
        sta dvd
        lda dvd+1
        adc qstep_hi,x
        sta dvd+1
        iny
        cpy #QW
        bne qcol
        inx
        cpx #QH
        bne qrow
        rts

; X:A = signed row -> A = row clamped to 0..SCRBOT
clamp_row
        cpx #0
        bmi czero
        bne cmax
        cmp #SCRBOT
        bcc +
cmax    lda #SCRBOT
+       rts
czero   lda #0
        rts

; X:A = table that the next edge writes
set_side
.if XBIG
        sta wput+1
        stx wput+2
        sta wputh+1
        inx
        stx wputh+2
.else
        sta fput+1
        stx fput+2
        sta wput+1
        stx wput+2
.fi
        rts

; one bit of A / dy16 (A = remainder < dy16), shifted into dvd
fracbit .macro
        asl a
        bcs over                ; 9 bit remainder
        cmp dy16
        bcc shift
        sbc dy16                ; no borrow: carry stays set
        bcs shift
over    sbc dy16
        sec
shift   rol dvd
        .endm

; walk (ex0,ey0)-(ex1,ey1), writing its side's table for the rows on screen
edge16  lda ey0
        cmp ey1
        bne +
        lda ey0+1
        cmp ey1+1
        bne +
        rts                     ; horizontal
+       lda ey1
        cmp ey0
        lda ey1+1
        sbc ey0+1
        bmi upward
        lda #<right             ; going down: right side
        ldx #>right
        jsr set_side
        jmp sorted
upward  lda #<left              ; going up: left side
        ldx #>left
        jsr set_side
        ldx #1                  ; swap the end points
-       lda ex0,x
        ldy ex1,x
        sta ex1,x
        sty ex0,x
        lda ey0,x
        ldy ey1,x
        sta ey1,x
        sty ey0,x
        dex
        bpl -
sorted  lda ey1+1               ; entirely above: ey1 <= 0
        bmi edrop
        ora ey1
        beq edrop
        lda ey0                 ; entirely below: ey0 >= SCRBOT
        cmp #SCRBOT
        lda ey0+1
        sbc #0
        bmi +
edrop   rts
+       sec
        lda ey1
        sbc ey0
        sta dy16
        lda ey1+1
        sbc ey0+1
        sta dy16+1
        ; dividend |dx| << 8
        sec
        lda ex1
        sbc ex0
        sta dvd+1
        lda ex1+1
        sbc ex0+1
        sta dvd+2
        sta sgn
        bpl +
        sec
        lda #0
        sbc dvd+1
        sta dvd+1
        lda #0
        sbc dvd+2
        sta dvd+2
+       lda #0
        sta dvd
        ldx dy16+1
        bne towide
        ldx dvd+2
        beq narrow
towide  jmp wide
narrow
        ; common case: |dx| and dy fit in a byte; short edges are in the table
        ldx dy16
        cpx #QH
        bcs divide
        lda dvd+1
        cmp #QW
        bcs divide
        ora qrowlo,x
        sta qlget+1
        sta qhget+1
        lda qrowhi,x
        sta qlget+2
        ora #>(QW * QH)
        sta qhget+2
qlget   lda QTAB                ; patched
        sta dvd
qhget   lda QTAB                ; patched
        sta dvd+1
        jmp divided             ; dvd+2 is 0
divide  ldx #0
        lda dvd+1               ; A = remainder
        cmp dy16
        bcs bigq
        stx dvd+1               ; |dx| < dy: the integer part is 0 (X = 0)
        jmp frac
bigq    lda #0
        ldx #8                  ; integer part
nloop   asl dvd+1
        rol a
        bcs +                   ; remainder above 255
        cmp dy16
        bcc ++
+       sbc dy16
        inc dvd+1
+       dex
        bne nloop
frac    .for i in range(8)      ; fraction bits, unrolled
        #fracbit
        .next
        jmp divided
wide    sta remd
        sta remd+1
        ldx #24                 ; restoring division, 24 by 16 bit
dloop   asl dvd
        rol dvd+1
        rol dvd+2
        rol remd
        rol remd+1
        sec
        lda remd
        sbc dy16
        tay
        lda remd+1
        sbc dy16+1
        bcc +
        sta remd+1
        sty remd
        inc dvd
+       dex
        bne dloop
divided bit sgn
        bmi +
        lda dvd
        sta slope
        lda dvd+1
        sta slope+1
        lda dvd+2
        sta slope+2
        jmp start_x
+       sec
        lda #0
        sbc dvd
        sta slope
        lda #0
        sbc dvd+1
        sta slope+1
        lda #0
        sbc dvd+2
        sta slope+2
start_x lda #$80                ; xa = ex0 + 0.5
        sta xa
        lda ex0
        sta xa+1
        lda ex0+1
        sta xa+2
        ldy ey0
        lda ey0+1
        bmi above
.if XBIG
        jmp visible
.else
        ; both ends inside 0..160: no clamping, 8.8 is enough
        lda ex0+1
        ora ex1+1
        bne tovis
.if SCRW < 255
        lda ex0
        cmp #SCRW + 1
        bcs tovis
        lda ex1
        cmp #SCRW + 1
        bcc inside
.else
        jmp inside              ; both ends are on the screen
.fi
tovis   jmp visible
inside
        ldx #SCRBOT             ; endrow = min(ey1, SCRBOT)
        lda ey1+1
        bne +
        lda ey1
        cmp #SCRBOT
        bcs +
        tax
+       stx endrow
fwalk   lda xa+1
fput    sta left,y              ; patched: left or right
        clc
        lda xa
        adc slope
        sta xa
        lda xa+1
        adc slope+1
        sta xa+1
        iny
        cpy endrow
        bne fwalk
        rts
.fi
above
        ; above the screen: xa += slope * -ey0 (slope and xa are consumed)
        sec
        lda #0
        sbc ey0
        sta ma
        lda #0
        sbc ey0+1
        sta ma+1
skip    lsr ma+1
        ror ma
        bcc +
        clc
        lda xa
        adc slope
        sta xa
        lda xa+1
        adc slope+1
        sta xa+1
        lda xa+2
        adc slope+2
        sta xa+2
+       lda ma
        ora ma+1
        beq skipped
        asl slope
        rol slope+1
        rol slope+2
        jmp skip
skipped ; slope was shifted while multiplying: compute it again from the quotient
        bit sgn
        bmi +
        lda dvd
        sta slope
        lda dvd+1
        sta slope+1
        lda dvd+2
        sta slope+2
        jmp ++
+       sec
        lda #0
        sbc dvd
        sta slope
        lda #0
        sbc dvd+1
        sta slope+1
        lda #0
        sbc dvd+2
        sta slope+2
+       ldy #0
visible ldx #SCRBOT             ; endrow = min(ey1, SCRBOT)
        lda ey1+1
        bne +
        lda ey1
        cmp #SCRBOT
        bcs +
        tax
+       stx endrow
walk
.if XBIG
        ldx xa+2
        lda xa+1
        cpx #>SCRW
        bcc wput                ; below the last page of the screen
        bne wout                ; negative or far right
        cmp #<SCRW + 1
        bcc wput
wout    lda #0
        tax
        bit xa+2
        bmi wput
        ldx #>SCRW
        lda #<SCRW
wput    sta left,y              ; patched: left or right
        txa
wputh   sta left + $100,y       ; patched: its high bytes
.else
        lda xa+2
        bmi wzero
        bne wmax
        lda xa+1
.if SCRW < 255
        cmp #SCRW + 1
        bcc wput
.else
        jmp wput
.fi
wmax    lda #SCRW
        bne wput
wzero   lda #0
wput    sta left,y              ; patched: left or right
.fi
        clc
        lda xa
        adc slope
        sta xa
        lda xa+1
        adc slope+1
        sta xa+1
        lda xa+2
        adc slope+2
        sta xa+2
        iny
        cpy endrow
        bne walk
        rts
