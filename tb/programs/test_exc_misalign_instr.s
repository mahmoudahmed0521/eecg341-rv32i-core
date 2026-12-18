    addi x5, x0, 6
    nop
    nop
    nop
    jalr x1, x5, 0
    addi x10, x0, 1
    addi x11, x0, 2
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
    addi x20, x0, 100
    ebreak
