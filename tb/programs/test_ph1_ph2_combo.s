    # 1. ALU -> branch forwarding (rs1 MEM/WB, rs2 EX/MEM) + flush
    addi x1, x0, 10
    addi x2, x0, 10
    beq  x1, x2, ok1
    addi x10, x0, 1
    ebreak
ok1:
    # 2. Load-use stall directly into branch (rs1)
    sw   x1, 0(x0)
    lw   x3, 0(x0)
    beq  x3, x1, ok2
    addi x10, x0, 2
    ebreak
ok2:
    # 3. Load-use stall directly into branch (rs2) + ALU after not-taken branch
    lw   x4, 0(x0)
    bne  x1, x4, bad3
    addi x5, x4, 5
    beq  x5, x4, bad3
    # 4. Taken branch after ALU forwarding; ecall right after must be flushed
    addi x6, x0, 15
    beq  x5, x6, ok4
    ecall
bad3:
    addi x10, x0, 3
    ebreak
ok4:
    # 5. Store -> load -> signed BLT with no NOPs
    addi x7, x0, -1
    sw   x7, 4(x0)
    lw   x8, 4(x0)
    blt  x8, x5, ok5
    ebreak
ok5:
    sw   x5, 8(x0)
    ebreak
