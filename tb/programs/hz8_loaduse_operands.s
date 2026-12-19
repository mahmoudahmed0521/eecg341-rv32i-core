# hz8_loaduse_operands.s — load-use where ONLY ONE operand depends on the load.
    addi x9, x0, 96       # base
    addi x1, x0, 11
    addi x2, x0, 31
    sw   x2, 0(x9)        # mem[96] = 31
    lw   x4, 0(x9)        # x4 = 31
    add  x5, x4, x1       # LOAD-USE via rs1 ONLY -> x5 = 42
    lw   x6, 0(x9)        # x6 = 31
    add  x7, x1, x6       # LOAD-USE via rs2 ONLY -> x7 = 42
    lw   x8, 0(x9)        # x8 = 31
    sub  x10, x8, x1      # rs1 only again, non-commutative -> x10 = 20
    ebreak
