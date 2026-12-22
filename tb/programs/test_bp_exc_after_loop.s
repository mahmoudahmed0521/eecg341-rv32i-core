# Predictor trained on a loop; loop exit is mispredicted, then ECALL traps
    addi x1, x0, 0
    addi x2, x0, 5
loop:
    addi x1, x1, 1
    bne  x1, x2, loop
    ecall
    addi x9, x0, 1
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
trap_handler:
    addi x20, x0, 999
    ebreak
