# JAL is trained in the BTB; beq exits the loop
    addi x1, x0, 0
    addi x2, x0, 10
top:
    addi x1, x1, 1
    beq  x1, x2, done
    jal  x0, top
done:
    addi x3, x0, 7
    ebreak
