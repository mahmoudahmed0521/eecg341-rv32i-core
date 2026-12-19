    # 1. JAL link value (PC+4 = 0x08) vs target (0x0c)
    addi x1, x0, 99
    jal  x1, skip_jal
    addi x10, x0, 1      # flushed
skip_jal:
    add  x2, x1, x0      # x2 must equal 0x08
    # 2. JALR link value (PC+4 = 0x1c) vs target (0x20), with forwarding into rs1
    addi x3, x0, 77
    addi x5, x0, 32      # 0x20 = skip_jalr
    jalr x3, x5, 0
    addi x10, x0, 2      # flushed
skip_jalr:
    add  x4, x3, x0      # x4 must equal 0x1c
    ebreak
