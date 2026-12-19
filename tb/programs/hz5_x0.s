# hz5_x0.s — x0 protection: x0 is never forwarded and never changes.
    addi x0, x0, 7        # write to x0 (discarded)
    add  x1, x0, x0       # must be 0
    addi x2, x0, 5        # x2 = 5
    add  x0, x2, x2       # computes 10, discarded
    add  x3, x0, x2       # must use 0, not forwarded 10 -> x3 = 5
    add  x4, x2, x0       # rs2 = x0                      -> x4 = 5
    lw   x0, 0(x0)        # load into x0 (discarded), must NOT stall/forward
    add  x5, x0, x2       # x0 still 0                    -> x5 = 5
    ebreak
