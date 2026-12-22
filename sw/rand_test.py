#!/usr/bin/env python3
"""
rand_test.py - Random-program stress test: RTL (Verilator) vs golden model.

Generates random RV32I programs (ALU ops, loads/stores, forward branches,
forward JAL, and nested counted loops that always terminate), runs each one
through sw/run_test.py, and reports how many match the golden model.

Usage (from the repo root, after 'make build'):
    python3 sw/rand_test.py --count 300 --seed 1
Failing programs are kept in rand_fail/ so you can debug them with
    make test PROGRAM=rand_fail/rand_<seed>.s
"""
import argparse, os, random, subprocess, sys

GEN_REGS = [1, 2, 3, 4, 7, 8, 9, 10, 13, 14]   # destinations
BASE = 5                                          # data base pointer (=256)
CNTS = [6, 11, 12]                                # loop counters (one per nesting level)
R_OPS = ["add", "sub", "and", "or", "xor", "slt", "sltu", "sll", "srl", "sra"]
I_OPS = ["addi", "andi", "ori", "xori", "slti", "sltiu"]
SH_OPS = ["slli", "srli", "srai"]
BR_OPS = ["beq", "bne", "blt", "bge", "bltu", "bgeu"]


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.n = 0
        self.out = []

    def lab(self):
        self.n += 1
        return f"L{self.n}"

    def src(self):
        return f"x{self.r.choice(GEN_REGS + [0, 0] + CNTS)}"

    def dst(self):
        return f"x{self.r.choice(GEN_REGS)}"

    def emit(self, s):
        self.out.append("    " + s)

    def simple(self):
        r = self.r
        k = r.random()
        if k < 0.30:
            self.emit(f"{r.choice(R_OPS)} {self.dst()}, {self.src()}, {self.src()}")
        elif k < 0.50:
            self.emit(f"{r.choice(I_OPS)} {self.dst()}, {self.src()}, {r.randint(-100, 100)}")
        elif k < 0.55:
            self.emit(f"{r.choice(SH_OPS)} {self.dst()}, {self.src()}, {r.randint(0, 31)}")
        elif k < 0.60:
            self.emit(f"lui {self.dst()}, {r.randint(0, 1000)}")
        elif k < 0.72:
            self.emit(f"lw {self.dst()}, {4 * r.randint(0, 15)}(x{BASE})")
        elif k < 0.80:
            self.emit(f"sw {self.src()}, {4 * r.randint(0, 15)}(x{BASE})")
        elif k < 0.84:
            self.emit(f"{r.choice(['lb', 'lbu'])} {self.dst()}, {r.randint(0, 63)}(x{BASE})")
        elif k < 0.87:
            self.emit(f"{r.choice(['lh', 'lhu'])} {self.dst()}, {2 * r.randint(0, 31)}(x{BASE})")
        elif k < 0.90:                       # byte store (value masked: golden_model.py
            self.emit(f"andi x15, {self.src()}, 255")   # crashes on oversized sb/sh values)
            self.emit(f"sb x15, {r.randint(0, 63)}(x{BASE})")
        elif k < 0.92:                       # half store (value masked to 16 bits)
            self.emit(f"slli x15, {self.src()}, 16")
            self.emit("srli x15, x15, 16")
            self.emit(f"sh x15, {2 * r.randint(0, 31)}(x{BASE})")
        else:   # load-use pair
            d = self.dst()
            self.emit(f"lw {d}, {4 * r.randint(0, 15)}(x{BASE})")
            self.emit(f"{r.choice(R_OPS)} {self.dst()}, {d}, {self.src()}")

    def item(self, depth):
        r = self.r
        k = r.random()
        if k < 0.55:
            self.simple()
        elif k < 0.80:                       # forward branch over 1-3 instructions
            l = self.lab()
            self.emit(f"{r.choice(BR_OPS)} {self.src()}, {self.src()}, {l}")
            for _ in range(r.randint(1, 3)):
                self.simple()
            self.out.append(f"{l}:")
        elif k < 0.88:                       # forward jal
            l = self.lab()
            self.emit(f"jal x0, {l}")
            for _ in range(r.randint(1, 2)):
                self.simple()
            self.out.append(f"{l}:")
        elif depth < len(CNTS):              # counted loop (always terminates)
            c = CNTS[depth]
            l = self.lab()
            self.emit(f"addi x{c}, x0, {r.randint(2, 8)}")
            self.out.append(f"{l}:")
            for _ in range(r.randint(2, 6)):
                self.item(depth + 1)
            self.emit(f"addi x{c}, x{c}, -1")
            self.emit(f"bne x{c}, x0, {l}")
        else:
            self.simple()

    def program(self):
        self.emit(f"addi x{BASE}, x0, 256")
        for g in GEN_REGS:
            self.emit(f"addi x{g}, x0, {self.r.randint(-50, 50)}")
        for _ in range(self.r.randint(8, 18)):
            self.item(0)
        self.emit("ebreak")
        return "\n".join(self.out) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--count", type=int, default=200)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--sim", default="obj_dir/Vtb_core")
    ap.add_argument("--max-cycles", type=int, default=20000)
    a = ap.parse_args()
    os.makedirs("rand_tmp", exist_ok=True)
    npass = nfail = 0
    for i in range(a.seed, a.seed + a.count):
        path = f"rand_tmp/rand_{i}.s"
        open(path, "w").write(Gen(i).program())
        p = subprocess.run([sys.executable, "sw/run_test.py", path, "--sim", a.sim,
                            "--max-cycles", str(a.max_cycles), "--trap-vector", "0x100"],
                           capture_output=True, text=True)
        if "PASS" in p.stdout and p.returncode == 0:
            npass += 1
        else:
            nfail += 1
            os.makedirs("rand_fail", exist_ok=True)
            os.replace(path, f"rand_fail/rand_{i}.s")
            print(f"FAIL seed {i}  (saved rand_fail/rand_{i}.s)")
    print(f"RANDOM TESTS: PASS={npass} FAIL={nfail}")
    sys.exit(1 if nfail else 0)


if __name__ == "__main__":
    main()
