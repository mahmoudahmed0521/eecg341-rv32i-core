#!/usr/bin/env python3
"""Generate the Phase 3b programs and page tables into tb/programs/."""
import os
from asm import assemble

OUT = os.path.join(os.path.dirname(__file__), "..", "tb", "programs")


def write(name, lines):
    src = "\n".join(lines) + "\n"
    with open(f"{OUT}/{name}.s", "w") as f:
        f.write(src)
    with open(f"{OUT}/{name}.hex", "w") as f:
        f.write("".join(f"{w:08x}\n" for w in assemble(src)))


def page_table(name, changes):
    """Identity table (R/W, last page read-only) with some entries replaced."""
    pt = [(i << 8) | (0x3 if i == 63 else 0x7) for i in range(64)]
    for vpn, (ppn, flags) in changes.items():
        pt[vpn] = (ppn << 8) | flags
    with open(f"{OUT}/{name}.pt", "w") as f:
        f.write("".join(f"{w:08x}\n" for w in pt))


def page_loop(pages, passes):
    """Each pass: one store and one load on each of `pages` pages (from page 1)."""
    return [f"    li   x10, {passes}", "outer:", "    li   x5, 0x100", f"    li   x6, {pages}",
            "inner:", "    sw   x10, 0(x5)", "    lw   x7, 0(x5)", "    add  x8, x8, x7",
            "    addi x5, x5, 256", "    addi x6, x6, -1", "    bne  x6, x0, inner",
            "    addi x10, x10, -1", "    bne  x10, x0, outer", "    ebreak"]


def with_handler(body, handler):
    """Pad with nops so that the trap handler sits at 0x100."""
    n = len(assemble("\n".join(body)))
    return body + ["    nop"] * (64 - n) + handler


# ---- hit-rate patterns (identity table) ----
write("tlb_same_page", ["    li   x5, 0x100", "    li   x6, 32", "loop:", "    sw   x6, 0(x5)",
                        "    lw   x7, 0(x5)", "    add  x8, x8, x7", "    addi x5, x5, 4",
                        "    addi x6, x6, -1", "    bne  x6, x0, loop", "    ebreak"])
write("tlb_fit_8pages", page_loop(8, 8))
write("tlb_thrash_12pages", page_loop(12, 8))
write("tlb_stride_walk", ["    li   x5, 0x100", "    li   x6, 256", "loop:", "    lw   x7, 0(x5)",
                          "    add  x8, x8, x7", "    addi x5, x5, 16", "    addi x6, x6, -1",
                          "    bne  x6, x0, loop", "    ebreak"])

# ---- non-identity mapping, still one-to-one so the golden trace must match ----
page_table("tlb_remap", {1: (5, 7), 5: (1, 7), 2: (40, 7), 40: (2, 7)})
write("tlb_remap", ["    li   x5, 0x100", "    li   x6, 0x500", "    li   x7, 0x200",
                    "    li   x1, 0x2b", "    sw   x1, 4(x5)", "    lw   x2, 4(x5)",
                    "    add  x3, x2, x2", "    sb   x3, 1(x6)", "    lbu  x4, 1(x6)",
                    "    sh   x3, 2(x7)", "    lh   x8, 2(x7)", "    lw   x9, 0(x7)",
                    "    sw   x9, 8(x5)", "    lw   x11, 8(x5)", "    ebreak"])

# ---- aliasing: VPN 2 and 3 -> PPN 6 (differs from golden on purpose) ----
page_table("tlb_alias", {2: (6, 7), 3: (6, 7)})
write("tlb_alias", ["    li   x5, 0x200", "    li   x6, 0x300", "    li   x7, 0x600",
                    "    li   x1, 123", "    sw   x1, 0(x5)", "    lw   x2, 0(x6)",
                    "    ebreak"])

# ---- page faults (entry 9 has V=0, entry 10 read-only) ----
page_table("tlb_fault", {9: (9, 6), 10: (10, 3)})   # 9: R|W set but V=0
write("tlb_fault_load", with_handler(
    ["    li   x5, 0x900", "    li   x2, 77", "    lw   x2, 0(x5)", "    li   x3, 1",
     "    ebreak"],
    ["    addi x4, x2, 0", "    ebreak"]))
for name, warm in (("tlb_fault_store_walk", []),
                   ("tlb_fault_store_hit", ["    lw   x6, 0(x5)"])):
    write(name, with_handler(
        ["    li   x5, 0xa00", "    li   x2, 85"] + warm +
        ["    sw   x2, 0(x5)", "    li   x3, 1", "    ebreak"],
        ["    lw   x4, 0(x5)", "    ebreak"]))
write("tlb_fault_range", with_handler(
    ["    li   x5, 0x4000", "    lw   x2, 0(x5)", "    li   x3, 1", "    ebreak"],
    ["    li   x4, 9", "    ebreak"]))

# ---- wrong-path load to an invalid page must not fault ----
write("tlb_wrongpath", ["    li   x5, 0x900", "    li   x6, 4", "loop:", "    beq  x0, x0, skip",
                        "    lw   x2, 0(x5)", "    sw   x6, 0(x5)", "skip:",
                        "    addi x6, x6, -1", "    bne  x6, x0, loop", "    ebreak"])
