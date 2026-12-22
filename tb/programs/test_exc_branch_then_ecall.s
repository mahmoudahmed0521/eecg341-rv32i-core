# test_exc_branch_then_ecall.s - a REAL exception right after a taken branch
# (the ecall in the shadow of the branch must NOT trap; the one at the target must)
    addi x1, x0, 5
    addi x2, x0, 5
    nop
    nop
    nop
    beq  x1, x2, hit      # taken
    ecall                 # wrong path: must not trap
hit:
    ecall                 # mepc must be 0x1C, mcause 11
    addi x10, x0, 1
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
    addi x20, x0, 111
    ebreak
