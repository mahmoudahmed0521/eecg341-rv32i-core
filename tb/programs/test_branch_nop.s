    addi x1, x0, 1
    addi x2, x0, 6
    addi x3, x0, 0
loop:
    add  x3, x3, x1
    addi x1, x1, 1
    addi x0, x0, 0
    addi x0, x0, 0
    addi x0, x0, 0
    bne  x1, x2, loop
    sw   x3, 4(x0)
    ebreak
