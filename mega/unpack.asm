; Unpacks what mega/pack.py packed (the format is described there): up_src -> up_dst, upwards.
up_src  = $f0                   ; 2 bytes
up_dst  = $f2                   ; 2 bytes
up_from = $f4                   ; 2 bytes
up_n    = $f6                   ; 2 bytes
up_bits = $f8
up_hi   = $f9
up_len  = $fa

unpack  lda #$80                ; no bits yet, only the mark behind the last one
        sta up_bits
up_next jsr up_bit
        bcs up_copy
        jsr up_byte             ; a byte as it is
        ldy #0
        sta (up_dst),y
        inc up_dst
        bne up_next
        inc up_dst + 1
        bne up_next
up_copy jsr up_bit
        bcs up_far
        jsr up_gamma            ; up to 256 bytes back
        inc up_n
        lda #0
        sta up_hi
        jsr up_byte
        jmp up_go
up_far  jsr up_gamma            ; any distance
        lda up_n + 1
        bne up_done             ; 256: the end
        dec up_n
        lda up_n
        sta up_hi
        jsr up_byte
        pha
        jsr up_gamma
        inc up_n
        inc up_n
        pla
up_go   eor #$ff                ; from = dst - 1 - the distance
        clc
        adc up_dst
        sta up_from
        lda up_hi
        eor #$ff
        adc up_dst + 1
        sta up_from + 1
        ldy #0
-       lda (up_from),y
        sta (up_dst),y
        iny
        cpy up_n
        bne -
        tya
        clc
        adc up_dst
        sta up_dst
        bcc up_next
        inc up_dst + 1
        bne up_next
up_done rts

; the next bit -> carry
up_bit  asl up_bits
        bne +
        jsr up_byte             ; (the mark just went to the carry, which up_byte keeps)
        rol a
        sta up_bits
+       rts

up_byte ldy #0
        lda (up_src),y
        inc up_src
        bne +
        inc up_src + 1
+       rts

; a number from 1 up -> up_n
up_gamma
        lda #1
        sta up_n
        lda #0
        sta up_n + 1
-       jsr up_bit
        bcc +
        jsr up_bit
        rol up_n
        rol up_n + 1
        jmp -
+       rts
