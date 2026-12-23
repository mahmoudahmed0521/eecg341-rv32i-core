    li   x5, 0x100
    li   x6, 256
loop:
    lw   x7, 0(x5)
    add  x8, x8, x7
    addi x5, x5, 16
    addi x6, x6, -1
    bne  x6, x0, loop
    ebreak
