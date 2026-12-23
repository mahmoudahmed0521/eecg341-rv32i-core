    li   x5, 0x100
    li   x6, 32
loop:
    sw   x6, 0(x5)
    lw   x7, 0(x5)
    add  x8, x8, x7
    addi x5, x5, 4
    addi x6, x6, -1
    bne  x6, x0, loop
    ebreak
