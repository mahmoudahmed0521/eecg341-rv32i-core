    li   x10, 8
outer:
    li   x5, 0x100
    li   x6, 12
inner:
    sw   x10, 0(x5)
    lw   x7, 0(x5)
    add  x8, x8, x7
    addi x5, x5, 256
    addi x6, x6, -1
    bne  x6, x0, inner
    addi x10, x10, -1
    bne  x10, x0, outer
    ebreak
