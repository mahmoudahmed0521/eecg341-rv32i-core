    li   x5, 0x200
    li   x6, 0x300
    li   x7, 0x600
    li   x1, 123
    sw   x1, 0(x5)
    lw   x2, 0(x6)
    ebreak
