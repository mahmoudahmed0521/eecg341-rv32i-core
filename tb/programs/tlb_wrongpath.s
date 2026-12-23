    li   x5, 0x900
    li   x6, 4
loop:
    beq  x0, x0, skip
    lw   x2, 0(x5)
    sw   x6, 0(x5)
skip:
    addi x6, x6, -1
    bne  x6, x0, loop
    ebreak
