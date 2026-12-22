    addi x1, x0, 0
    addi x2, x0, 40
    addi x3, x0, 0
loop:
    andi x4, x1, 1
    beq  x4, x0, skip
    addi x3, x3, 1
skip:
    addi x1, x1, 1
    bne  x1, x2, loop
    ebreak
