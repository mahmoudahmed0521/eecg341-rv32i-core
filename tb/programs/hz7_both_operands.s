# hz7_both_operands.s — rs1 and rs2 forwarded from DIFFERENT producers,
# plus a longer mixed dependency chain.
    addi x1, x0, 3
    addi x2, x0, 4
    add  x3, x1, x2       # rs1: MEM/WB (x1), rs2: EX/MEM (x2) -> x3 = 7
    sub  x4, x3, x1       # rs1: EX/MEM, rs2: older            -> x4 = 4
    sub  x5, x2, x3       # rs1: MEM/WB, rs2: MEM/WB           -> x5 = -3
    xor  x6, x5, x4       # rs1: EX/MEM, rs2: MEM/WB
    slt  x7, x5, x6       # signed compare on forwarded values
    ebreak
