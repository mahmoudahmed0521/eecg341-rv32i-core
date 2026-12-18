    addi x1, x0, 77
    addi x2, x0, 999
    nop
    nop
    nop
    sw   x1, 0(x0)
    sw   x2, 2(x0)
    addi x10, x0, 1
# Pad 56 NOPs so trap_handler starts at PC = 0x100
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
    nop
trap_handler:
    lw   x21, 0(x0)
    addi x20, x0, 666
    ebreak
