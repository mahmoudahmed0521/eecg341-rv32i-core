# Predicted loop branch whose condition comes from a load-use stall
    addi x5, x0, 64
    addi x1, x0, 8
    sw   x1, 0(x5)
    addi x2, x0, 0
loop:
    lw   x3, 0(x5)
    addi x3, x3, -1
    sw   x3, 0(x5)
    addi x2, x2, 1
    bne  x3, x0, loop
    ebreak
