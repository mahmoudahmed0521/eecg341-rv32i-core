# Misaligned load faults in MEM while a predicted-taken bne is in EX (trap must win,
# predictor must not be trained by the squashed branch)
    addi x1, x0, 0
    addi x2, x0, 8
    addi x5, x0, 256
loop:
    addi x1, x1, 1
    xori x6, x1, 4
    sltiu x6, x6, 1
    add  x7, x5, x6
    lw   x8, 0(x7)
    bne  x1, x2, loop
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
trap_handler:
    addi x20, x0, 999
    ebreak
