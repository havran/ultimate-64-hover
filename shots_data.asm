; The variables of the shots (shots.asm), low in memory: the code does not fit next to them.
f_cool  .byte 0                 ; ticks until the next shot is allowed
sk_n    .byte 0                 ; shots in view
sk_on   .byte 0                 ; some shot is being covered by the polygons drawn now
sv_rl   .byte 0
sv_rh   .byte 0
sv_row  .byte 0
skm_hi   .byte 0
skm_w    .byte 0
skm_a    .byte 0
skm_m    .byte 0
skm_x    .byte 0
skc_bank .byte 0
skc_b    .byte 0
skc_x    .byte 0
sk_act  .fill S_NSHOT, 0        ; the shot's tile row is behind: it is covered by what is drawn now
sk_cov  .fill S_NSHOT * 4, 0    ; the cover of its 4 x 4 pixels, a nibble a row
sv_sy   .fill S_NSHOT, 0        ; where it is on the 160 x 80 picture
sv_sxa  .fill S_NSHOT, 0
sv_rowa .fill S_NSHOT, 0        ; and its tile row
sh_i    .byte 0
sv_t    .byte 0
sv_zh   .byte 0
sv_r    .byte 0
sv_m    .byte 0
sv_sx   .byte 0
sh_xl   .fill S_NSHOT, 0
sh_xh   .fill S_NSHOT, 0
sh_zl   .fill S_NSHOT, 0
sh_zh   .fill S_NSHOT, 0
sh_al   .fill S_NSHOT, 0
sh_ah   .fill S_NSHOT, 0
sh_vxl  .fill S_NSHOT, 0
sh_vxh  .fill S_NSHOT, 0
sh_vzl  .fill S_NSHOT, 0
sh_vzh  .fill S_NSHOT, 0
sh_life .fill S_NSHOT, 0
sv_on   .fill S_NSHOT, 0
sv_xl   .fill S_NSHOT, 0
sv_xh   .fill S_NSHOT, 0
sv_y    .fill S_NSHOT, 0
