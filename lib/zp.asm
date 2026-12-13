; shared zero page layout and build switches' defaults
        .weak
FREERUN = 0
SHOWFPS = -1            ; counter in the corner: -1 = on, except in the test harness
        .endweak
COUNTER = SHOWFPS < 0 ? 1 - TEST : SHOWFPS     ; outside .weak: it must see -D TEST

; ------------------------------------------------------------ zero page
vbl     = $09           ; video frames, counted by the FPS interrupt
ticks   = $0a
rate    = $0b           ; 50 or 60
rendered = $3b          ; 2 bytes: frames shown in the current second
fps     = $3d           ; 2 bytes: frames shown in the last second
maxline = $3f
nosync  = $78           ; 1 = flip at once, do not wait for the display (SPACE)
keyheld = $79
keyframe = $7a
backhi  = $02           ; high byte of the back buffer bitmap: $60 or $e0
framecnt = $03
ang     = $04           ; 3 bytes: rotation angles a, b, c
fp      = $07           ; 2 bytes: frame pointer (PRECALC)

sx      = $10           ; 8 bytes  \
sy      = $18           ; 8 bytes   > geometry of the current frame, contiguous
flevel  = $20           ; 6 bytes  /  0 = face culled

px      = $26           ; 4 bytes: polygon vertices
py      = $2a           ; 4 bytes
level   = $2e
ymin    = $2f
ymax    = $30

x0      = $31
y0      = $32
x1      = $33
y1      = $34
edy     = $35
quo     = $36           ; 2 bytes: slope, 8.8
xacc    = $38           ; 2 bytes
dsign   = $3a

p0      = $40           ; row pointers: line 0 / line 1, columns 0..31
p1      = $42
p2      = $44           ; the same plus 256 for columns 32..39
p3      = $46
pat     = $48
pat0    = $49           ; 2 bytes: pattern for even / odd rows
lm      = $4b
rm      = $4c
cl      = $4d
cr      = $4e
chend   = $50           ; 2 bytes
first   = $52
pmask   = $53
pimask  = $54
pbits   = $55

prod    = $56           ; 2 bytes
sm_sign = $58
sm_a    = $59
sm_b    = $5a
acc     = $5b           ; 2 bytes
vec     = $5d           ; 3 bytes
mat     = $60           ; 9 bytes: matrix columns, then 3 bytes: light in model space
rs      = $6c
rc      = $6d
np      = $6e
vidx    = $6f
tmp     = $70
fidx    = $71
recipv  = $72
ddx1    = $73
ddy1    = $74
ddx2    = $75
ddy2    = $76
dstep   = $77

