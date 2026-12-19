# phase0_basic.s — Hazard-free RV32I baseline smoke test
# Every producer and consumer is separated by at least 3 instructions.

    addi x1, x0, 10        # x1 = 10  (0x0000000a)
    addi x2, x0, 25        # x2 = 25  (0x00000019)
    lui  x3, 1             # x3 = 0x00001000
    nop
    nop
    nop
    add  x4, x1, x2        # x4 = 35  (0x00000023)
    sub  x5, x2, x1        # x5 = 15  (0x0000000f)
    xor  x6, x3, x1        # x6 = 0x0000100a
    nop
    nop
    nop
    sw   x4, 0(x0)         # mem[0] = 0x00000023
    sw   x5, 4(x0)         # mem[4] = 0x0000000f
    nop
    nop
    nop
    lw   x7, 0(x0)         # x7 = 0x00000023
    lw   x8, 4(x0)         # x8 = 0x0000000f
    nop
    nop
    nop
    add  x9, x7, x8        # x9 = 50  (0x00000032)
    nop
    nop
    nop
    ebreak
