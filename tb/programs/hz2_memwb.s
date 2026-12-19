# hz2_memwb.s — MEM/WB forwarding: one unrelated instruction between
# producer and consumer.
    addi x1, x0, 7        # x1 = 7
    addi x5, x0, 1        # unrelated
    add  x2, x1, x1       # producer 2 ahead (MEM/WB)   -> x2 = 14
    addi x6, x0, 2        # unrelated
    add  x3, x2, x6       # x2 from MEM/WB              -> x3 = 16
    ebreak
