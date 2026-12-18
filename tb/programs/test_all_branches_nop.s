    addi x1, x0, 5
    addi x2, x0, 5
    addi x3, x0, -1
    addi x4, x0, 10
    addi x0, x0, 0
    addi x0, x0, 0
    addi x0, x0, 0
    # 1. BEQ taken (5 == 5)
    beq  x1, x2, beq_t_ok
    addi x10, x0, 1
    addi x20, x0, 1
beq_t_ok:
    # 2. BEQ not-taken (5 != 10)
    beq  x1, x4, beq_nt_bad
    addi x11, x0, 2
beq_nt_bad:
    # 3. BNE taken (5 != 10)
    bne  x1, x4, bne_t_ok
    addi x10, x0, 3
    addi x20, x0, 3
bne_t_ok:
    # 4. BNE not-taken (5 == 5)
    bne  x1, x2, bne_nt_bad
    addi x12, x0, 4
bne_nt_bad:
    # 5. BLT taken (-1 < 10 signed)
    blt  x3, x4, blt_t_ok
    addi x10, x0, 5
    addi x20, x0, 5
blt_t_ok:
    # 6. BLT not-taken (10 < -1 false signed)
    blt  x4, x3, blt_nt_bad
    addi x13, x0, 6
blt_nt_bad:
    # 7. BGE taken (10 >= -1 signed)
    bge  x4, x3, bge_t_ok
    addi x10, x0, 7
    addi x20, x0, 7
bge_t_ok:
    # 8. BGE not-taken (-1 >= 10 false signed)
    bge  x3, x4, bge_nt_bad
    addi x14, x0, 8
bge_nt_bad:
    # 9. BLTU taken (10 < 0xFFFFFFFF unsigned)
    bltu x4, x3, bltu_t_ok
    addi x10, x0, 9
    addi x20, x0, 9
bltu_t_ok:
    # 10. BLTU not-taken (0xFFFFFFFF < 10 false unsigned)
    bltu x3, x4, bltu_nt_bad
    addi x15, x0, 10
bltu_nt_bad:
    # 11. BGEU taken (0xFFFFFFFF >= 10 unsigned)
    bgeu x3, x4, bgeu_t_ok
    addi x10, x0, 11
    addi x20, x0, 11
bgeu_t_ok:
    # 12. BGEU not-taken (10 >= 0xFFFFFFFF false unsigned)
    bgeu x4, x3, bgeu_nt_bad
    addi x16, x0, 12
bgeu_nt_bad:
    ebreak
