    addi x1, x0, 42
    nop
    nop
    nop
    sw   x1, 0(x0)
    lw   x2, 2(x0)
    addi x10, x0, 1
# Pad 57 NOPs so trap_handler starts at PC = 0x100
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
    nop
trap_handler:
    addi x20, x0, 444
    ebreak
