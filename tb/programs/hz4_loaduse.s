# hz4_loaduse.s — load-use stall (1 cycle) and the no-stall cases.
    addi x9, x0, 64       # base address
    addi x1, x0, 21
    sw   x1, 0(x9)        # mem[64] = 21 (store data via forwarding)
    lw   x4, 0(x9)        # x4 = 21
    add  x5, x4, x4       # LOAD-USE: 1 stall, then MEM/WB fwd -> x5 = 42
    lw   x6, 0(x9)        # x6 = 21
    addi x7, x0, 1        # independent instruction
    add  x8, x6, x7       # NO stall needed (MEM/WB fwd)       -> x8 = 22
    lw   x10, 0(x9)       # x10 = 21
    sw   x10, 4(x9)       # LOAD-USE on store data (rs2): stall -> mem[68] = 21
    lw   x11, 4(x9)       # x11 = 21
    add  x12, x11, x11    # LOAD-USE on both operands          -> x12 = 42
    ebreak
