#!/usr/bin/env python3
"""Generate cache-oriented RV32I test programs (.hex) with a tiny assembler.

Programs exercise: byte/half/word loads+stores (sign/zero extension), write
hit/miss (no-allocate), conflict misses (same index, different tag), streaming
loops with spatial/temporal locality, and load-use hazards on cache hits/misses.
"""
import os, sys

OUT = sys.argv[1] if len(sys.argv) > 1 else "tb/programs"

def r(x): return x & 0x1F
def i_type(op, f3, rd, rs1, imm): return ((imm & 0xFFF) << 20) | (r(rs1) << 15) | (f3 << 12) | (r(rd) << 7) | op
def s_type(f3, rs1, rs2, imm):
    return (((imm >> 5) & 0x7F) << 25) | (r(rs2) << 20) | (r(rs1) << 15) | (f3 << 12) | ((imm & 0x1F) << 7) | 0x23
def b_type(f3, rs1, rs2, off):
    return (((off >> 12) & 1) << 31) | (((off >> 5) & 0x3F) << 25) | (r(rs2) << 20) | (r(rs1) << 15) | \
           (f3 << 12) | (((off >> 1) & 0xF) << 8) | (((off >> 11) & 1) << 7) | 0x63
def r_type(f7, f3, rd, rs1, rs2): return (f7 << 25) | (r(rs2) << 20) | (r(rs1) << 15) | (f3 << 12) | (r(rd) << 7) | 0x33

class Asm:
    def __init__(self): self.items = []; self.labels = {}
    def label(self, n): self.labels[n] = len(self.items)
    def emit(self, w): self.items.append(("w", w))
    def addi(self, rd, rs1, imm): self.emit(i_type(0x13, 0, rd, rs1, imm))
    def add(self, rd, rs1, rs2): self.emit(r_type(0, 0, rd, rs1, rs2))
    def sub(self, rd, rs1, rs2): self.emit(r_type(0x20, 0, rd, rs1, rs2))
    def lui(self, rd, imm20): self.emit(((imm20 & 0xFFFFF) << 12) | (r(rd) << 7) | 0x37)
    def li(self, rd, val):
        val &= 0xFFFFFFFF
        lo = val & 0xFFF
        if lo >= 0x800: lo -= 0x1000
        hi = ((val - lo) >> 12) & 0xFFFFF
        if hi: self.lui(rd, hi); self.addi(rd, rd, lo)
        else: self.addi(rd, 0, lo)
    def lw(self, rd, rs1, imm): self.emit(i_type(0x03, 2, rd, rs1, imm))
    def lh(self, rd, rs1, imm): self.emit(i_type(0x03, 1, rd, rs1, imm))
    def lhu(self, rd, rs1, imm): self.emit(i_type(0x03, 5, rd, rs1, imm))
    def lb(self, rd, rs1, imm): self.emit(i_type(0x03, 0, rd, rs1, imm))
    def lbu(self, rd, rs1, imm): self.emit(i_type(0x03, 4, rd, rs1, imm))
    def sw(self, rs2, rs1, imm): self.emit(s_type(2, rs1, rs2, imm))
    def sh(self, rs2, rs1, imm): self.emit(s_type(1, rs1, rs2, imm))
    def sb(self, rs2, rs1, imm): self.emit(s_type(0, rs1, rs2, imm))
    def bne(self, rs1, rs2, lab): self.items.append(("b", 1, rs1, rs2, lab))
    def beq(self, rs1, rs2, lab): self.items.append(("b", 0, rs1, rs2, lab))
    def ebreak(self): self.emit(0x00100073)
    def words(self):
        out = []
        for idx, it in enumerate(self.items):
            if it[0] == "w": out.append(it[1])
            else:
                _, f3, rs1, rs2, lab = it
                out.append(b_type(f3, rs1, rs2, (self.labels[lab] - idx) * 4))
        return out
    def save(self, name):
        with open(os.path.join(OUT, name), "w") as f:
            f.write("\n".join(f"{w:08x}" for w in self.words()) + "\n")

# 1) byte / halfword / word access mix with sign and zero extension
a = Asm()
a.li(1, 0x200); a.li(2, 0xDEADBEEF); a.li(3, 0x80F17F01)
a.sw(2, 1, 0); a.sw(3, 1, 4)                       # write misses (no allocate)
for off in range(4):  a.lb(10, 1, off); a.lbu(11, 1, off)   # first load fills the line
for off in (0, 2):    a.lh(12, 1, off); a.lhu(13, 1, off)
for off in range(4, 8): a.lb(14, 1, off); a.lbu(15, 1, off)
for off in (4, 6):    a.lh(16, 1, off); a.lhu(17, 1, off)
a.li(4, 0x5A)
for off in range(4):  a.sb(4, 1, off); a.lw(5, 1, 0); a.addi(4, 4, 1)    # write hits, RMW lanes
a.li(6, 0xBEEF); a.sh(6, 1, 2); a.lw(5, 1, 0); a.sh(6, 1, 4); a.lw(5, 1, 4)
a.lw(7, 1, 0); a.add(8, 7, 7)                                         # load-use on a hit
a.ebreak(); a.save("cache_byte_half_word.hex")

# 2) conflict thrash: same index, different tag (0x400 vs 0x500), 12 iterations
a = Asm()
a.li(1, 0x400); a.li(2, 0x500); a.li(3, 0x11111111); a.li(4, 0x22222222)
a.sw(3, 1, 0); a.sw(4, 2, 0); a.li(5, 0); a.li(6, 12)
a.label("loop")
a.lw(7, 1, 0); a.lw(8, 2, 0); a.add(9, 7, 8); a.sw(9, 1, 4)
a.lw(10, 1, 4); a.addi(5, 5, 1); a.bne(5, 6, "loop")
a.ebreak(); a.save("cache_conflict.hex")

# 3) stream: init 32 words, sum them twice (spatial + temporal locality)
a = Asm()
a.li(1, 0x800); a.li(2, 0); a.li(3, 32); a.addi(4, 1, 0)
a.label("init")
a.sw(2, 4, 0); a.addi(4, 4, 4); a.addi(2, 2, 3); a.addi(3, 3, -1); a.bne(3, 0, "init")
a.li(9, 0); a.li(8, 2)
a.label("pass")
a.addi(4, 1, 0); a.li(3, 32)
a.label("sum")
a.lw(5, 4, 0); a.add(9, 9, 5); a.addi(4, 4, 4); a.addi(3, 3, -1); a.bne(3, 0, "sum")
a.addi(8, 8, -1); a.bne(8, 0, "pass")
a.sw(9, 1, 128); a.lw(10, 1, 128)
a.ebreak(); a.save("cache_stream_locality.hex")

# 4) dependent load chains / store-then-load / byte writes into filled lines
a = Asm()
a.li(1, 0x600)
for k in range(8): a.li(2, 0x100 * (k + 1) + k); a.sw(2, 1, 4 * k)
a.lw(3, 1, 0); a.lw(4, 1, 4); a.add(5, 3, 4)          # misses then hits back to back
a.lw(6, 1, 8); a.lw(7, 1, 12); a.add(8, 6, 7)
a.li(2, 0x7F); a.sb(2, 1, 1); a.lbu(9, 1, 1); a.lb(10, 1, 1)
a.li(2, 0xFF); a.sb(2, 1, 2); a.lb(11, 1, 2); a.lbu(12, 1, 2)
a.sw(5, 1, 16); a.lw(13, 1, 16); a.add(14, 13, 13)
a.lw(15, 1, 28); a.sw(15, 1, 24); a.lw(16, 1, 24)
a.ebreak(); a.save("cache_dependent_chain.hex")

# 5) many-line sweep: touches > 16 lines (evictions across all 16 sets) then re-reads
a = Asm()
a.li(1, 0xA00); a.li(3, 40); a.addi(4, 1, 0); a.li(2, 1)
a.label("w")
a.sw(2, 4, 0); a.addi(4, 4, 16); a.addi(2, 2, 7); a.addi(3, 3, -1); a.bne(3, 0, "w")
a.li(9, 0); a.li(3, 40); a.addi(4, 1, 0)
a.label("r1")
a.lw(5, 4, 0); a.add(9, 9, 5); a.addi(4, 4, 16); a.addi(3, 3, -1); a.bne(3, 0, "r1")
a.li(3, 8); a.addi(4, 1, 0)
a.label("r2")
a.lw(5, 4, 0); a.add(9, 9, 5); a.addi(4, 4, 16); a.addi(3, 3, -1); a.bne(3, 0, "r2")
a.ebreak(); a.save("cache_sweep_evict.hex")
# 6) forwarding across a cache stall: a producer right before a stalling load/store,
#    consumed by the instruction frozen in EX while MEM waits
a = Asm()
a.li(2, 0x700); a.li(11, 0x1234)
a.addi(5, 0, 7)
a.lw(3, 2, 0)              # read miss -> stall
a.add(6, 5, 5)             # consumer of x5 (producer was just ahead of the stalled load)
a.addi(7, 0, 9)
a.sw(7, 2, 0)              # write -> stall
a.sub(8, 7, 5)             # consumes x7 (just ahead of the store) and x5
a.addi(12, 11, 1)
a.lw(9, 2, 0)              # read hit
a.add(10, 9, 7)
a.addi(13, 0, 21)
a.lw(14, 2, 64)            # miss in another set
a.add(15, 13, 13)          # consumes x13 across the stall
a.sh(13, 2, 2)             # RMW store (WRITE_READ + WRITE_MEM)
a.add(16, 13, 6)
a.lw(17, 2, 0)
a.ebreak(); a.save("cache_stall_forwarding.hex")

# 7) branch/jump sitting in EX while the cache stalls MEM
a = Asm()
a.li(2, 0x740); a.li(3, 0); a.li(4, 6)
a.label("L")
a.lw(5, 2, 0)              # miss/hit mix
a.addi(3, 3, 1)
a.sw(3, 2, 0)
a.bne(3, 4, "L")           # branch resolves in EX right behind the stalling store
a.lw(6, 2, 0)
a.ebreak(); a.save("cache_branch_over_stall.hex")
print("generated 7 programs in", OUT)
