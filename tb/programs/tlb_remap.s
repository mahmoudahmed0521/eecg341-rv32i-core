    li   x5, 0x100
    li   x6, 0x500
    li   x7, 0x200
    li   x1, 0x2b
    sw   x1, 4(x5)
    lw   x2, 4(x5)
    add  x3, x2, x2
    sb   x3, 1(x6)
    lbu  x4, 1(x6)
    sh   x3, 2(x7)
    lh   x8, 2(x7)
    lw   x9, 0(x7)
    sw   x9, 8(x5)
    lw   x11, 8(x5)
    ebreak
