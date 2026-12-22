    addi x1, x0, 0
    addi x2, x0, 10
    addi x5, x0, 10
    addi x3, x0, 0
outer:
    addi x4, x0, 0
inner:
    add  x3, x3, x4
    addi x4, x4, 1
    bne  x4, x5, inner
    addi x1, x1, 1
    bne  x1, x2, outer
    ebreak
