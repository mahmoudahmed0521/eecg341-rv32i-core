// ============================================================
// hazard_unit.sv — PHASE 1
// ------------------------------------------------------------
// 1. FORWARDING (fwd_a_sel, fwd_b_sel)
//      2'b00 = no forwarding (use ID/EX register value)
//      2'b01 = forward from EX/MEM  (newest producer, wins ties)
//      2'b10 = forward from MEM/WB  (older producer)
//    Never forwards when the producer's destination is x0 or when
//    the producer does not write a register (reg_write = 0).
//
// 2. LOAD-USE STALL (stall_if, stall_id, bubble_ex)
//    A load in EX has no data until MEM, so a consumer in ID right
//    behind it must wait one cycle: freeze PC (stall_if), freeze
//    IF/ID (stall_id), and turn ID/EX into a bubble (bubble_ex).
//    Next cycle the load is in MEM, idex_mem_read is 0 (bubble),
//    the stall drops, and the consumer is later served from MEM/WB.
// ============================================================
module hazard_unit import rv32i_pkg::*; (
    input  logic [4:0] id_rs1_addr,
    input  logic [4:0] id_rs2_addr,

    input  logic [4:0] idex_rs1_addr,
    input  logic [4:0] idex_rs2_addr,
    input  logic [4:0] idex_rd_addr,
    input  logic       idex_mem_read,

    input  logic [4:0] exmem_rd_addr,
    input  logic       exmem_reg_write,

    input  logic [4:0] memwb_rd_addr,
    input  logic       memwb_reg_write,

    output logic [1:0] fwd_a_sel,
    output logic [1:0] fwd_b_sel,
    output logic       stall_if,
    output logic       stall_id,
    output logic       bubble_ex
);

  logic exmem_valid;   // EX/MEM holds a real register write (not x0)
  logic memwb_valid;   // MEM/WB holds a real register write (not x0)
  logic load_use;

  assign exmem_valid = exmem_reg_write && (exmem_rd_addr != 5'd0);
  assign memwb_valid = memwb_reg_write && (memwb_rd_addr != 5'd0);

  // ---------------- Forwarding ----------------
  // EX/MEM is checked first so the newest value wins.
  always_comb begin
    if (exmem_valid && (exmem_rd_addr == idex_rs1_addr))
      fwd_a_sel = 2'b01;
    else if (memwb_valid && (memwb_rd_addr == idex_rs1_addr))
      fwd_a_sel = 2'b10;
    else
      fwd_a_sel = 2'b00;

    if (exmem_valid && (exmem_rd_addr == idex_rs2_addr))
      fwd_b_sel = 2'b01;
    else if (memwb_valid && (memwb_rd_addr == idex_rs2_addr))
      fwd_b_sel = 2'b10;
    else
      fwd_b_sel = 2'b00;
  end

  // ---------------- Load-use stall ----------------
  assign load_use = idex_mem_read && (idex_rd_addr != 5'd0) &&
                    ((idex_rd_addr == id_rs1_addr) ||
                     (idex_rd_addr == id_rs2_addr));

  assign stall_if  = load_use;
  assign stall_id  = load_use;
  assign bubble_ex = load_use;

endmodule : hazard_unit
