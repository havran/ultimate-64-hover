; Joystick test: both control ports live. Four arrows light up with the directions, a ball (a sprite)
; moves with the stick, and three buttons: fire, and the SID's analogue lines POT X and POT Y, where a
; second and a third fire button are wired (C64GS style: the button connects the line to +5 V, so a
; pressed one reads about 0, else 255). Under those two: the value now, the lowest and the highest seen;
; SPACE forgets the last two. Runs at 1 MHz on any C64.
;
;   64tass -a -q mega/joytest.asm -o mega/joytest.prg

SCREEN  = $0400
COLOUR  = $d800
BALL    = $0340                 ; the sprite (the cassette buffer)
OFF     = 11                    ; a thing not pressed: dark grey
TEXT    = 15
ITEMS   = 7                     ; of a port: up, down, left, right, fire, POT X, POT Y
ptr     = $fb                   ; a screen address

PANEL1  = 1                     ; the two panels' columns, 17 wide
PANEL2  = 22
BALLX   = 24 + 8 * 7 + 4        ; the ball in the middle of a panel's arrows (in column 0)
BALLY   = 50 + 8 * 8 + 5
THROW   = 11                    ; pixels it moves

        * = $0801
        .word (+), 2026
        .null $9e, "2061"
+       .word 0

start   sei
        lda #$7f                ; no interrupts: the KERNAL would scan the keyboard on the same lines
        sta $dc0d
        lda $dc0d
        lda #0
        sta $d020
        sta $d021
        sta $dc03               ; port B in: stick 1, the keyboard's rows
        lda #$c0                ; port A: only the two lines that choose the port of the POTs out
        sta $dc02
        sta $dc00
        ldx #0                  ; the screen
-       .for page = 0, page < 4, page += 1
        lda art + page * 250,x
        sta SCREEN + page * 250,x
        lda #TEXT
        sta COLOUR + page * 250,x
        .next
        inx
        cpx #250
        bne -
        ldx #62                 ; the balls: sprites 0 and 1
-       lda disc,x
        sta BALL,x
        dex
        bpl -
        lda #BALL / 64
        sta SCREEN + $3f8
        sta SCREEN + $3f9
        lda #0
        sta $d017
        sta $d01b
        sta $d01c
        sta $d01d
        jsr forget
        jsr limits
        jsr show
        lda #3
        sta $d015

main    lda #$40                ; the POTs of port 1 (this also selects the keyboard's column 7)
        sta $dc00
        jsr frame
        lda $d419
        sta pot
        lda $d41a
        sta pot + 1
        lda $dc01               ; SPACE: row 4
        sta keys
        lda #$c0                ; no column: the sticks alone
        sta $dc00
        lda $dc01
        sta joy
        lda $dc00
        sta joy + 1
        lda #$80                ; the POTs of port 2
        sta $dc00
        jsr frame
        lda $d419
        sta pot + 2
        lda $d41a
        sta pot + 3
        lda keys
        and #$10
        bne +
        lda joy                 ; (fire of port 1 pulls the same line)
        and #$10
        beq +
        jsr forget
+       jsr limits
        jsr show
        jmp main

; until the end of the next line 250; the SID measures the POTs every 512 cycles, so a frame is plenty
frame   lda #250
-       cmp $d012
        beq -
-       cmp $d012
        bne -
        rts

forget  ldx #3
-       lda #255
        sta low,x
        lda #0
        sta high,x
        dex
        bpl -
        rts

limits  ldx #3
-       lda pot,x
        cmp low,x
        bcs +
        sta low,x
+       cmp high,x
        bcc +
        sta high,x
+       dex
        bpl -
        rts

show    ldx #1                  ; the balls (first: the beam has just left the picture)
balls   txa
        asl a
        tay                     ; Y = 2 * the port
        lda joy,x
        lsr a
        lsr a
        and #3                  ; bit 0 left, bit 1 right, 0 = pressed
        sta dir
        txa
        asl a
        asl a
        ora dir
        sta dir                 ; 4 * the port + that
        stx port
        tax
        lda ball_x,x
        sta $d000,y
        lda ball_hi,x
        ldx port
        sta msb,x
        lda joy,x
        and #3                  ; up, down
        tax
        lda ball_y,x
        sta $d001,y
        ldx port
        lda joy,x
        and #16                 ; red with fire
        beq +
        lda #1 ^ 10
+       eor #10
        sta $d027,x
        dex
        bpl balls
        lda msb
        ora msb + 1
        sta $d010

        ldx #0                  ; the colour of every item
        stx changed
        stx port
ports   ldy port
        lda joy,y
        sta dir
        lda #5                  ; the switches
        sta count
-       lsr dir                 ; C = 0: pressed
        jsr item
        dec count
        bne -
        tya                     ; the two POTs: below 128 pressed
        asl a
        tay
        lda pot,y
        cmp #128
        jsr item
        lda pot + 1,y
        cmp #128
        jsr item
        inc port
        cpx #2 * ITEMS
        bne ports
        lda changed
        beq numbers
        ldx #0                  ; something changed: paint
-       .for page = 0, page < 4, page += 1
        ldy map + page * 250,x
        bmi +
        lda now,y
        sta COLOUR + page * 250,x
+
        .next
        inx
        cpx #250
        bne -

numbers ldx #3                  ; the POT lines
-       lda pt_lo,x
        sta ptr
        lda pt_hi,x
        sta ptr + 1
        ldy #0
        lda pot,x
        jsr number
        ldy #40
        lda low,x
        jsr number
        ldy #80
        lda high,x
        jsr number
        dex
        bpl -
        rts

; item X (then X + 1) is pressed if C = 0: its colour in now, changed if it is another
item    lda #OFF
        bcs +
        lda lit,x
+       cmp now,x
        beq +
        sta now,x
        inc changed
+       inx
        rts

; A as three digits at ptr + Y
number  sta value
        lda #$30 - 1
        sta digit
        lda value
        sec
-       inc digit
        sbc #100
        bcs -
        adc #100
        sta value
        lda digit
        sta (ptr),y
        iny
        lda #$30 - 1
        sta digit
        lda value
        sec
-       inc digit
        sbc #10
        bcs -
        adc #10
        sta value
        lda digit
        sta (ptr),y
        iny
        lda value
        ora #$30
        sta (ptr),y
        rts

; by the two lines (0 = pressed): both, the first (left, up), the second (right, down), none
bx      = (0, THROW, -THROW, 0)         ; (bit 0 low: left; index 2 = left, 1 = right)
ball_x  .byte <(8 * PANEL1 + BALLX + bx), <(8 * PANEL2 + BALLX + bx)
ball_hi .byte >(8 * PANEL1 + BALLX + bx), (>(8 * PANEL2 + BALLX + bx)) * 2
ball_y  .byte BALLY + bx

lit     .byte 13, 13, 13, 13, 10, 7, 14
        .byte 13, 13, 13, 13, 10, 7, 14
now     .fill 2 * ITEMS, 0

pt      = (PANEL1 + 7, PANEL1 + 13, PANEL2 + 7, PANEL2 + 13)    ; in the order of pot
pt_lo   .byte <(SCREEN + 21 * 40 + pt)
pt_hi   .byte >(SCREEN + 21 * 40 + pt)

disc    .for y = 0, y < 21, y += 1      ; a disc of radius 10
bits    .var 0
        .for x = 0, x < 24, x += 1
bits    .var bits * 2 + ((2 * x - 23) ** 2 + (2 * y - 20) ** 2 <= 420)
        .next
        .byte bits >> 16, (bits >> 8) & 255, bits & 255
        .next

; the panels: what is drawn, and which item each character belongs to. / \ ` , are the four triangles,
; # a full block, ! @ % the digits 1 2 3 reversed
        .enc "art"
        .cdef "  ", 32
        .cdef "az", 1
        .cdef "09", $30
        .cdef "::", $3a
        .cdef "##", $a0
        .cdef "//", $e9
        .cdef "\\", $df
        .cdef "``", $5f
        .cdef ",,", $69
        .cdef "!!", $b1
        .cdef "@@", $b2
        .cdef "%%", $b3
        .enc "item1"
        .cdef "  ", $ff
        .cdef "ag", 0
        .enc "item2"
        .cdef "  ", $ff
        .cdef "ag", ITEMS
        .enc "none"

blank   = "                 "
panel   .var []
panel   .var panel .. [("        /\       ", "        aa       ")]
panel   .var panel .. [("       /##\      ", "       aaaa      ")]
panel   .var panel .. [("        ##       ", "        aa       ")]
panel   .var panel .. [("        ##       ", "        aa       ")]
panel   .var panel .. [("    /        \   ", "    c        d   ")]
panel   .var panel .. [("   /###    ###\  ", "   cccc    dddd  ")]
panel   .var panel .. [("   `###    ###,  ", "   cccc    dddd  ")]
panel   .var panel .. [("    `        ,   ", "    c        d   ")]
panel   .var panel .. [("        ##       ", "        bb       ")]
panel   .var panel .. [("        ##       ", "        bb       ")]
panel   .var panel .. [("       `##,      ", "       bbbb      ")]
panel   .var panel .. [("        `,       ", "        bb       ")]
panel   .var panel .. [(blank, blank)]
panel   .var panel .. [("/###\ /###\ /###\", "eeeee fffff ggggg")]
panel   .var panel .. [("##!## ##@## ##%##", "eeeee fffff ggggg")]
panel   .var panel .. [("`###, `###, `###,", "eeeee fffff ggggg")]
panel   .var panel .. [(" fire pot x pot y", blank)]
panel   .var panel .. [("now    000   000 ", blank)]
panel   .var panel .. [("low    000   000 ", blank)]
panel   .var panel .. [("high   000   000 ", blank)]

art     .enc "art"
        .text "             joystick test              "
        .text "                                        "
        .text "       port 1               port 2      "
        .text "                                        "
        .for r in panel
        .text " ", r[0], "    ", r[0], " "
        .next
        .text "       space: forget low and high       "
        .cerror * - art != 1000, "the screen is not 25 lines"

map     .fill 160, $ff
        .for r in panel
        .byte $ff
        .enc "item1"
        .text r[1]
        .fill 4, $ff
        .enc "item2"
        .text r[1]
        .byte $ff
        .next
        .fill 40, $ff
        .cerror * - map != 1000, "the map is not 25 lines"

joy     .fill 2, $ff            ; port 1, port 2
pot     .fill 4, $ff            ; port 1 x, y, port 2 x, y
low     .fill 4, 0
high    .fill 4, 0
msb     .fill 2, 0
keys    .byte 0
port    .byte 0
dir     .byte 0
count   .byte 0
changed .byte 0
value   .byte 0
digit   .byte 0
