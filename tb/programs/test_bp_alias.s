# Two branches that share one BHT/BTB entry (PC differs by 0x100) - tests tag/replace logic
    addi x1, x0, 0
    addi x2, x0, 6
loopA:
    addi x1, x1, 1
    bne  x1, x2, loopA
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
    nop
    nop
    addi x3, x0, 0
    addi x4, x0, 6
loopB:
    addi x3, x3, 1
    bne  x3, x4, loopB
    ebreak
