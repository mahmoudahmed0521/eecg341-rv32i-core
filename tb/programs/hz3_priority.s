# hz3_priority.s — both EX/MEM and MEM/WB match the same register;
# the NEWER value (EX/MEM) must win.
    addi x1, x0, 1        # x1 = 1  (older)
    addi x1, x0, 2        # x1 = 2  (newer)
    add  x2, x1, x0       # must read 2, NOT 1          -> x2 = 2
    addi x1, x0, 3
    addi x1, x1, 10       # EX/MEM forward              -> x1 = 13
    addi x1, x1, 100      # EX/MEM forward              -> x1 = 113
    add  x3, x1, x1       # both operands same producer -> x3 = 226
    ebreak
