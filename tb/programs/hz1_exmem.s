# hz1_exmem.s — EX/MEM forwarding: consumer directly behind its producer.
# No nops, no stalls expected.
    addi x1, x0, 5        # x1 = 5
    add  x2, x1, x1       # producer 1 ahead (EX/MEM)  -> x2 = 10
    add  x3, x2, x2       # chain, EX/MEM again        -> x3 = 20
    add  x4, x3, x2       # rs1 from EX/MEM, rs2 from MEM/WB -> x4 = 30
    ebreak
