# hz6_store_fwd.s — forwarding into STORE data (rs2) and store address (rs1).
    addi x9, x0, 128      # base
    addi x1, x0, 99
    add  x2, x1, x1       # x2 = 198
    sw   x2, 0(x9)        # rs2 from EX/MEM, rs1 (x9) from regfile/MEM/WB
    addi x3, x0, 7
    addi x9, x9, 4        # x9 = 132 (new base)
    sw   x3, 0(x9)        # rs1 from EX/MEM (x9), rs2 from MEM/WB (x3)
    lw   x4, -4(x9)       # x4 = 198
    lw   x5, 0(x9)        # x5 = 7
    ebreak
