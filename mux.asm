; Sprite multiplexer (reference: ref/lander_mux.py, which says what the tables mean).
;
; mx_clear     start a frame's list of sprites
; mx_new       X = index of a new entry (carry set: the list is full); the caller fills the vs_ arrays
; mx_commit    sort the list and build the prime (registers at the start of the frame) and the events
;              (later pictures of the same hardware sprite, one raster interrupt each)
; mx_prime     (not in the test) write the prime and arm the first event; also called by the interrupt at
;              the start of every video frame
; mx_irq       (not in the test) the raster interrupt: the events, then the frame interrupt at line 251
;              (it also does what fps_irq does)
;
; The caller keeps interrupts off from mx_commit to the end of mx_prime, and has set mx_scr to the
; sprite pointers of the screen RAM that is shown: $43f8 or $c3f8.

MX_HEIGHT = 21
MX_GAP = 3
MX_MAXY = 250
MX_FRAME = 251
MX_MAXEV = 16
MX_MAXVS = 32

mx_scr  = $0c                   ; 2 bytes: sprite pointers of the screen RAM that is shown
mx_kp   = $0e                   ; 2 bytes: the key array of the sort

mx_clear
        lda #0
        sta vs_n
        rts

mx_new
        ldx vs_n
        cpx #MX_MAXVS
        bcs +
        inc vs_n
        clc
+       rts

; sort mx_ord (indexes 0 .. A - 1) by the bytes at (mx_kp), stable; A = the count, not 0
mx_isort
        sta mx_n
        ldx #0
-       txa
        sta mx_ord,x
        inx
        cpx mx_n
        bne -
        ldx #1
si_i    cpx mx_n
        bcs si_done
        stx mx_i
        lda mx_ord,x
        sta mx_v
        tay
        lda (mx_kp),y
        sta mx_key
si_sh   txa
        beq si_put
        ldy mx_ord-1,x
        lda (mx_kp),y
        cmp mx_key
        bcc si_put
        beq si_put
        lda mx_ord-1,x          ; larger: one place up
        sta mx_ord,x
        dex
        jmp si_sh
si_put  lda mx_v
        sta mx_ord,x
        ldx mx_i
        inx
        jmp si_i
si_done rts

mx_commit
        lda #0
        ldx #7
-       sta pr_used,x
        sta mx_free,x
        dex
        bpl -
        sta mx_nev
        sta mx_enable
        sta mx_msb
        lda #255
        ldx #7
-       sta mx_pin,x
        sta mx_pin2,x
        dex
        bpl -
        lda vs_n
        bne +
        rts
+       ldy #0                  ; the first picture of every pinned hardware sprite
mc_pin  lda vs_hw,y
        cmp #$ff
        beq mc_pn
        tax
        lda vs_y,y
        cmp #MX_MAXY + 1
        bcs mc_pn
        cmp mx_pin,x
        bcs mc_pn2
        pha                     ; earlier than the first: it becomes the second
        lda mx_pin,x
        sta mx_pin2,x
        pla
        sta mx_pin,x
        jmp mc_pn
mc_pn2  sta mx_pin2,x
mc_pn   iny
        cpy vs_n
        bne mc_pin
        lda #<vs_y
        sta mx_kp
        lda #>vs_y
        sta mx_kp+1
        lda vs_n
        jsr mx_isort
        ldx #0
mc_loop cpx vs_n
        bcc +
        jmp mc_events
+       stx mx_k
        ldy mx_ord,x            ; Y = the entry
        lda vs_y,y
        cmp #MX_MAXY + 1
        bcc +
        jmp mc_events           ; this and every later entry is too low
+       sta mx_y
        lda vs_hw,y
        cmp #$ff
        beq mc_pool
        sta mx_h                ; pinned: the next one on this hardware sprite is the one to dodge now
        tax
        lda mx_pin2,x
        sta mx_pin,x
        lda #255
        sta mx_pin2,x
        jmp mc_have
mc_pool ldx #7                  ; the highest hardware sprite that is free at this y
mp_lp   lda mx_free,x
        clc
        adc #MX_GAP
        bcs mp_no
        cmp mx_y
        beq +
        bcs mp_no               ; it is still busy
+       lda mx_pin,x
        cmp #255
        beq mp_ok
        lda mx_y                ; a pinned picture is still to come: this one must be done before it
        clc
        adc #MX_HEIGHT + MX_GAP
        bcs mp_no
        cmp mx_pin,x
        beq mp_ok
        bcc mp_ok
mp_no   dex
        bpl mp_lp
        jmp mc_next             ; none is free: dropped
mp_ok   stx mx_h
mc_have lda pr_used,x
        beq mc_first
        lda mx_nev
        cmp #MX_MAXEV
        bcc mc_first
        jmp mc_next             ; no room for another event: dropped
mc_first
        lda pr_used,x
        bne mc_event
        lda #1                  ; its first picture: in the prime
        sta pr_used,x
        lda vs_xlo,y
        sta pr_x,x
        lda mx_y
        sta pr_y,x
        lda vs_ptr,y
        sta pr_ptr,x
        lda vs_col,y
        sta pr_col,x
        lda mx_bit,x
        ora mx_enable
        sta mx_enable
        lda vs_xhi,y
        beq mc_free
        lda mx_bit,x
        ora mx_msb
        sta mx_msb
        jmp mc_free
mc_event
        lda mx_bit,x
        sta mx_b
        txa
        asl a
        sta mx_t
        lda mx_free,x           ; the line after the previous picture ended
        clc
        adc #1
        sta mx_line
        ldx mx_nev
        lda mx_t
        sta ev_reg,x
        lda mx_line
        sta ev_line,x
        lda vs_xlo,y
        sta ev_x,x
        lda mx_y
        sta ev_y,x
        lda vs_ptr,y
        sta ev_ptr,x
        lda vs_col,y
        sta ev_col,x
        lda mx_b
        eor #$ff
        sta ev_clr,x
        lda vs_xhi,y
        beq +
        lda mx_b
+       sta ev_set,x
        inc mx_nev
mc_free ldx mx_h                ; free again after the 21 lines (255 at most)
        lda mx_y
        clc
        adc #MX_HEIGHT
        bcc +
        lda #255
+       sta mx_free,x
mc_next ldx mx_k
        inx
        jmp mc_loop
mc_events
        lda mx_nev
        beq mc_end
        lda #<ev_line
        sta mx_kp
        lda #>ev_line
        sta mx_kp+1
        lda mx_nev
        jsr mx_isort
        ldx mx_nev
-       dex
        lda mx_ord,x
        sta ev_ord,x
        cpx #0
        bne -
mc_end  rts

.if !TEST
.if !COUNTER
mx_init                         ; without the frame counter nothing else sets the interrupt up
        sei
        lda #<mx_irq
        sta $fffe
        lda #>mx_irq
        sta $ffff
        lda #MX_FRAME
        sta $d012
        lda $d011
        and #$7f                ; raster compare bit 8 = 0
        sta $d011
        lda #$ff
        sta $d019
        lda #1
        sta $d01a
        cli
        rts
.fi

mx_prime
        ldx #7
-       lda pr_used,x
        beq +
        txa
        asl a
        tay
        lda pr_x,x
        sta $d000,y
        lda pr_y,x
        sta $d001,y
        lda pr_col,x
        sta $d027,x
        txa
        tay
        lda pr_ptr,x
        sta (mx_scr),y
+       dex
        bpl -
        lda mx_msb
        sta $d010
        lda mx_enable
        sta $d015
        lda #0
        sta mx_ev
        lda mx_nev
        beq mp_frame
        ldx ev_ord
        lda ev_line,x
        sta mx_t
        bit $d011
        bmi mp_arm              ; the frame is over (line 256 or more): the next one starts with the first event
        ldy $d012
        cpy #MX_FRAME
        bcs mp_arm
        tya                     ; in the middle of a frame (no sync mode): if its first event has
        clc                     ; gone by, skip the events of this frame, but keep the frame interrupt
        adc #3
        cmp mx_t
        bcc mp_arm
        lda mx_nev
        sta mx_ev
mp_frame
        lda #MX_FRAME
        sta $d012
        rts
mp_arm  lda mx_t
        sta $d012
        rts

mx_irq  pha
        txa
        pha
        tya
        pha
        lda #1
        sta $d019
        ldx mx_ev
        cpx mx_nev
        beq mi_frame
        ldy ev_ord,x
        lda $d012
        cmp ev_line,y
        bcs mi_do
        jmp mi_out              ; too early: the event was done at once, its interrupt came as well
mi_frame
        bit $d011
        bmi +
        lda $d012
        cmp #MX_FRAME
        bcc mi_out
+
.if COUNTER
        jsr fps_vbl
.else
        inc vbl                 ; wait_flip waits for it
.fi
        jsr mx_prime
        jmp mi_out
mi_do   ldx ev_reg,y            ; X = 2 * hardware sprite
        lda ev_x,y
        sta $d000,x
        lda ev_y,y
        sta $d001,x
        lda $d010
        and ev_clr,y
        ora ev_set,y
        sta $d010
        txa
        lsr a
        tax
        lda ev_col,y
        sta $d027,x
        lda ev_ptr,y
        pha
        txa
        tay
        pla
        sta (mx_scr),y
        inc mx_ev
        ldx mx_ev
        cpx mx_nev
        beq mi_last
        ldy ev_ord,x
        lda ev_line,y
        cmp $d012
        bcc mi_do               ; the line has come: the next one now
        beq mi_do
        sta $d012
        lda $d012               ; and not while setting it
        cmp ev_line,y
        bcs mi_do
        jmp mi_out
mi_last lda #MX_FRAME
        sta $d012
mi_out  pla
        tay
        pla
        tax
        pla
        rti
.fi

mx_bit  .byte 1, 2, 4, 8, 16, 32, 64, 128

vs_n    .byte 0                 ; the entries of the frame
vs_xlo  .fill MX_MAXVS, 0
vs_xhi  .fill MX_MAXVS, 0
vs_y    .fill MX_MAXVS, 0
vs_ptr  .fill MX_MAXVS, 0
vs_col  .fill MX_MAXVS, 0
vs_hw   .fill MX_MAXVS, 0       ; 0 .. 7: pinned to that hardware sprite, $ff: any that is free

pr_used .fill 8, 0              ; the prime, by hardware sprite
pr_x    .fill 8, 0
pr_y    .fill 8, 0
pr_ptr  .fill 8, 0
pr_col  .fill 8, 0
mx_enable .byte 0               ; $d015 and $d010 of the prime
mx_msb  .byte 0

ev_line .fill MX_MAXEV, 0       ; the events, in the order they were made
ev_reg  .fill MX_MAXEV, 0       ; 2 * hardware sprite
ev_x    .fill MX_MAXEV, 0
ev_y    .fill MX_MAXEV, 0
ev_ptr  .fill MX_MAXEV, 0
ev_col  .fill MX_MAXEV, 0
ev_set  .fill MX_MAXEV, 0       ; ninth bit of x: bit to set in $d010 (or 0), and the mask to keep
ev_clr  .fill MX_MAXEV, 0
ev_ord  .fill MX_MAXEV, 0       ; the order of the lines
mx_nev  .byte 0
mx_ev   .byte 0                 ; the next event (position in ev_ord)

mx_ord  .fill MX_MAXVS, 0
mx_free .fill 8, 0              ; the line each hardware sprite's last picture ends
mx_pin  .fill 8, 0              ; the y of the next pinned picture of each hardware sprite not placed yet, 255: none
mx_pin2 .fill 8, 0              ; and the one after it
mx_n    .byte 0
mx_i    .byte 0
mx_v    .byte 0
mx_key  .byte 0
mx_k    .byte 0
mx_y    .byte 0
mx_h    .byte 0
mx_line .byte 0
mx_b    .byte 0
mx_t    .byte 0
