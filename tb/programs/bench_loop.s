    addi x1, x0, 0
    addi x2, x0, 100
    addi x3, x0, 0
loop:
    add  x3, x3, x1
    addi x1, x1, 1
    bne  x1, x2, loop
    ebreak
