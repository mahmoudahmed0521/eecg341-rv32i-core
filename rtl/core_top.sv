// ============================================================
// core_top.sv — 5-stage in-order RV32I pipeline top level.
//
// Phase 2a: Adds conditional branch redirect and precise
// exception handling (instruction misaligned, illegal, ECALL,
// misaligned load/store) with full pipeline flush and redirect
// to TRAP_VECTOR.
//
// Retirement is observed by tb/tb_core.sv via hierarchical
// references into the MEM/WB registers (memwb_*_q). Do not
// rename those signals without updating tb/tb_core.sv.
// ============================================================
module core_top import rv32i_pkg::*; #(
    parameter logic [31:0] TRAP_VECTOR = 32'h0000_0100
) (
    input logic clk,
    input logic rst_n
);

  // ================= IF =================
  logic [31:0] if_pc, if_instr;
  logic        stall_if, stall_id, bubble_ex;
  logic        ex_jump_taken;
  logic        jump_taken_ex;
  logic [31:0] jump_target_ex;
  logic        trap_taken_mem;
  logic        pc_redirect;
  logic [31:0] pc_redirect_target;

  // Trap in MEM has higher priority than branch/jump in EX
  assign pc_redirect        = trap_taken_mem || jump_taken_ex;
  assign pc_redirect_target = trap_taken_mem ? TRAP_VECTOR : jump_target_ex;

  if_stage if_stage_inst (
      .clk           (clk),
      .rst_n         (rst_n),
      .stall         (stall_if && !pc_redirect),
      .pc_sel_jump   (pc_redirect),
      .pc_jump_target(pc_redirect_target),
      .pc_out        (if_pc),
      .instr_out     (if_instr)
  );

  // ============== IF/ID register ==============
  logic        ifid_valid_q;
  logic [31:0] ifid_pc_q, ifid_instr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifid_valid_q <= 1'b0;
      ifid_pc_q    <= 32'd0;
      ifid_instr_q <= 32'h0000_0013; // NOP
    end else if (pc_redirect) begin
      ifid_valid_q <= 1'b0;
      ifid_pc_q    <= 32'd0;
      ifid_instr_q <= 32'h0000_0013;
    end else if (!stall_id) begin
      ifid_valid_q <= 1'b1;
      ifid_pc_q    <= if_pc;
      ifid_instr_q <= if_instr;
    end
  end

  // ================= ID =================
  logic [4:0]  id_rs1_addr, id_rs2_addr, id_rd_addr;
  logic [31:0] id_rs1_data, id_rs2_data, id_imm;
  ctrl_t       id_ctrl;

  logic [4:0]  wb_rd_addr;
  logic [31:0] wb_rd_data;
  logic        wb_rd_we;

  id_stage id_stage_inst (
      .clk       (clk),
      .instr     (ifid_instr_q),
      .wb_rd_addr(wb_rd_addr),
      .wb_rd_data(wb_rd_data),
      .wb_rd_we  (wb_rd_we),
      .rs1_addr  (id_rs1_addr),
      .rs2_addr  (id_rs2_addr),
      .rd_addr   (id_rd_addr),
      .rs1_data  (id_rs1_data),
      .rs2_data  (id_rs2_data),
      .imm       (id_imm),
      .ctrl      (id_ctrl)
  );

  // ============== ID/EX register ==============
  logic        idex_valid_q;
  logic [31:0] idex_pc_q, idex_rs1_q, idex_rs2_q, idex_imm_q;
  logic [4:0]  idex_rs1_addr_q, idex_rs2_addr_q, idex_rd_addr_q;
  ctrl_t       idex_ctrl_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idex_valid_q    <= 1'b0;
      idex_ctrl_q     <= '0;
      idex_pc_q       <= 32'd0;
      idex_rs1_q      <= 32'd0;
      idex_rs2_q      <= 32'd0;
      idex_imm_q      <= 32'd0;
      idex_rs1_addr_q <= 5'd0;
      idex_rs2_addr_q <= 5'd0;
      idex_rd_addr_q  <= 5'd0;
    end else if (pc_redirect || bubble_ex) begin
      idex_valid_q    <= 1'b0;
      idex_ctrl_q     <= '0;
      idex_pc_q       <= 32'd0;
      idex_rs1_q      <= 32'd0;
      idex_rs2_q      <= 32'd0;
      idex_imm_q      <= 32'd0;
      idex_rs1_addr_q <= 5'd0;
      idex_rs2_addr_q <= 5'd0;
      idex_rd_addr_q  <= 5'd0;
    end else begin
      idex_valid_q    <= ifid_valid_q;
      idex_ctrl_q     <= ifid_valid_q ? id_ctrl : '0;
      idex_pc_q       <= ifid_pc_q;
      idex_rs1_q      <= id_rs1_data;
      idex_rs2_q      <= id_rs2_data;
      idex_imm_q      <= id_imm;
      idex_rs1_addr_q <= id_rs1_addr;
      idex_rs2_addr_q <= id_rs2_addr;
      idex_rd_addr_q  <= id_rd_addr;
    end
  end

  // ================= EX =================
  logic [31:0] ex_alu_result, ex_store_data;
  logic [1:0]  fwd_a_sel, fwd_b_sel;
  logic [31:0] exmem_alu_result_q, exmem_pc4_q, exmem_fwd_data, memwb_wb_data_q;
  ctrl_t       exmem_ctrl_q;

  // Forward PC+4 for JAL/JALR, otherwise ALU result
  assign exmem_fwd_data = (exmem_ctrl_q.wb_sel == WB_PC4) ? exmem_pc4_q : exmem_alu_result_q;

  ex_stage ex_stage_inst (
      .ctrl          (idex_ctrl_q),
      .pc            (idex_pc_q),
      .rs1_data      (idex_rs1_q),
      .rs2_data      (idex_rs2_q),
      .imm           (idex_imm_q),
      .fwd_a_sel     (fwd_a_sel),
      .fwd_b_sel     (fwd_b_sel),
      .fwd_exmem_data(exmem_fwd_data),
      .fwd_memwb_data(memwb_wb_data_q),
      .alu_result    (ex_alu_result),
      .store_data    (ex_store_data),
      .jump_target   (jump_target_ex),
      .jump_taken    (ex_jump_taken)
  );

  assign jump_taken_ex = idex_valid_q && ex_jump_taken;

  // ============== EX/MEM register ==============
  logic        exmem_valid_q;
  logic [31:0] exmem_pc_q;
  logic [31:0] exmem_store_data_q;
  logic [4:0]  exmem_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc_q         <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else if (trap_taken_mem) begin
      // Squash younger instruction that was in EX
      exmem_valid_q      <= 1'b0;
      exmem_ctrl_q       <= '0;
      exmem_alu_result_q <= 32'd0;
      exmem_store_data_q <= 32'd0;
      exmem_pc_q         <= 32'd0;
      exmem_pc4_q        <= 32'd0;
      exmem_rd_addr_q    <= 5'd0;
    end else begin
      exmem_valid_q      <= idex_valid_q;
      exmem_ctrl_q       <= idex_ctrl_q;
      exmem_alu_result_q <= ex_alu_result;
      exmem_store_data_q <= ex_store_data;
      exmem_pc_q         <= idex_pc_q;
      exmem_pc4_q        <= idex_pc_q + 32'd4;
      exmem_rd_addr_q    <= idex_rd_addr_q;
    end
  end

  // ================= MEM & Precise Exceptions =================
  logic        exc_instr_misalign_mem;
  logic        exc_illegal_mem;
  logic        exc_ecall_mem;
  logic        exc_load_misalign_mem;
  logic        exc_store_misalign_mem;
  logic        mem_misalign_addr;
  logic [31:0] trap_cause_mem;
  logic        mem_stage_valid;
  ctrl_t       mem_stage_ctrl;
  logic [31:0] mem_rdata;

  // Standard RISC-V mcause codes:
  //   0 = instruction address misaligned
  //   2 = illegal instruction
  //   4 = load address misaligned
  //   6 = store address misaligned
  //  11 = environment call from M-mode (ECALL)
  always_comb begin
    unique case (exmem_ctrl_q.mem_size)
      2'b01:   mem_misalign_addr = exmem_alu_result_q[0];
      2'b10:   mem_misalign_addr = (exmem_alu_result_q[1:0] != 2'b00);
      default: mem_misalign_addr = 1'b0;
    endcase

    exc_instr_misalign_mem = exmem_valid_q && (exmem_pc_q[1:0] != 2'b00);
    exc_illegal_mem        = exmem_valid_q && exmem_ctrl_q.illegal;
    exc_ecall_mem          = exmem_valid_q && exmem_ctrl_q.is_ecall;
    exc_load_misalign_mem  = exmem_valid_q && exmem_ctrl_q.mem_read  && mem_misalign_addr;
    exc_store_misalign_mem = exmem_valid_q && exmem_ctrl_q.mem_write && mem_misalign_addr;

    trap_taken_mem = exc_instr_misalign_mem ||
                     exc_illegal_mem        ||
                     exc_ecall_mem          ||
                     exc_load_misalign_mem  ||
                     exc_store_misalign_mem;

    if (exc_instr_misalign_mem)      trap_cause_mem = 32'd0;
    else if (exc_illegal_mem)        trap_cause_mem = 32'd2;
    else if (exc_ecall_mem)          trap_cause_mem = 32'd11;
    else if (exc_load_misalign_mem)  trap_cause_mem = 32'd4;
    else if (exc_store_misalign_mem) trap_cause_mem = 32'd6;
    else                             trap_cause_mem = 32'd0;

    // Prevent faulting store/load from having any memory side effect
    mem_stage_valid = exmem_valid_q && !trap_taken_mem;
    mem_stage_ctrl  = '0;
    if (!trap_taken_mem) begin
      mem_stage_ctrl = exmem_ctrl_q;
    end
  end

  // Recorded trap state (inspect in dump.vcd)
  logic        trap_pulse_q;
  logic [31:0] mepc_q;
  logic [31:0] mcause_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      trap_pulse_q <= 1'b0;
      mepc_q       <= 32'd0;
      mcause_q     <= 32'd0;
    end else begin
      trap_pulse_q <= trap_taken_mem;
      if (trap_taken_mem) begin
        mepc_q   <= exmem_pc_q;
        mcause_q <= trap_cause_mem;
      end
    end
  end

  mem_stage mem_stage_inst (
      .clk       (clk),
      .valid     (mem_stage_valid),
      .ctrl      (mem_stage_ctrl),
      .alu_result(exmem_alu_result_q),
      .store_data(exmem_store_data_q),
      .mem_rdata (mem_rdata)
  );

  // ============== MEM/WB register ==============
  logic        memwb_valid_q;
  ctrl_t       memwb_ctrl_q;
  logic [31:0] memwb_alu_result_q, memwb_mem_rdata_q, memwb_pc4_q;
  logic [31:0] memwb_store_addr_q, memwb_store_data_q;
  logic [4:0]  memwb_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      memwb_valid_q       <= 1'b0;
      memwb_ctrl_q        <= '0;
      memwb_alu_result_q  <= 32'd0;
      memwb_mem_rdata_q   <= 32'd0;
      memwb_pc4_q         <= 32'd0;
      memwb_rd_addr_q     <= 5'd0;
      memwb_store_addr_q  <= 32'd0;
      memwb_store_data_q  <= 32'd0;
    end else if (trap_taken_mem) begin
      // Squash the faulting instruction itself so it never writes rd or retires
      memwb_valid_q       <= 1'b0;
      memwb_ctrl_q        <= '0;
      memwb_alu_result_q  <= 32'd0;
      memwb_mem_rdata_q   <= 32'd0;
      memwb_pc4_q         <= 32'd0;
      memwb_rd_addr_q     <= 5'd0;
      memwb_store_addr_q  <= 32'd0;
      memwb_store_data_q  <= 32'd0;
    end else begin
      memwb_valid_q       <= exmem_valid_q;
      memwb_ctrl_q        <= exmem_ctrl_q;
      memwb_alu_result_q  <= exmem_alu_result_q;
      memwb_mem_rdata_q   <= mem_rdata;
      memwb_pc4_q         <= exmem_pc4_q;
      memwb_rd_addr_q     <= exmem_rd_addr_q;
      memwb_store_addr_q  <= exmem_alu_result_q;
      memwb_store_data_q  <= exmem_store_data_q;
    end
  end

  // ================= WB =================
  wb_stage wb_stage_inst (
      .ctrl      (memwb_ctrl_q),
      .alu_result(memwb_alu_result_q),
      .mem_rdata (memwb_mem_rdata_q),
      .pc_plus4  (memwb_pc4_q),
      .wb_data   (memwb_wb_data_q)
  );

  assign wb_rd_addr = memwb_rd_addr_q;
  assign wb_rd_data = memwb_wb_data_q;
  assign wb_rd_we   = memwb_valid_q && memwb_ctrl_q.reg_write;

  // ================= Hazard Unit =================
  hazard_unit hazard_unit_inst (
      .id_rs1_addr    (id_rs1_addr),
      .id_rs2_addr    (id_rs2_addr),
      .idex_rs1_addr  (idex_rs1_addr_q),
      .idex_rs2_addr  (idex_rs2_addr_q),
      .idex_rd_addr   (idex_rd_addr_q),
      .idex_mem_read  (idex_valid_q && idex_ctrl_q.mem_read),
      .exmem_rd_addr  (exmem_rd_addr_q),
      .exmem_reg_write(exmem_valid_q && exmem_ctrl_q.reg_write),
      .memwb_rd_addr  (memwb_rd_addr_q),
      .memwb_reg_write(memwb_valid_q && memwb_ctrl_q.reg_write),
      .fwd_a_sel      (fwd_a_sel),
      .fwd_b_sel      (fwd_b_sel),
      .stall_if       (stall_if),
      .stall_id       (stall_id),
      .bubble_ex      (bubble_ex)
  );

  // ============== Bonus: pipeline invariant assertions ==============
  logic        chk_stall_q, chk_redirect_q, chk_trap_q;
  logic [31:0] chk_if_pc_q, chk_ifid_pc_q, chk_ifid_instr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      chk_stall_q      <= 1'b0;
      chk_redirect_q   <= 1'b0;
      chk_trap_q       <= 1'b0;
      chk_if_pc_q      <= 32'd0;
      chk_ifid_pc_q    <= 32'd0;
      chk_ifid_instr_q <= 32'd0;
    end else begin
      chk_stall_q      <= stall_id && !pc_redirect;
      chk_redirect_q   <= pc_redirect;
      chk_trap_q       <= trap_taken_mem;
      chk_if_pc_q      <= if_pc;
      chk_ifid_pc_q    <= ifid_pc_q;
      chk_ifid_instr_q <= ifid_instr_q;

      // 1. x0: reads as zero and is never a forwarding source
      a_x0_read: assert ((id_rs1_addr != 5'd0 || id_rs1_data == 32'd0) &&
                         (id_rs2_addr != 5'd0 || id_rs2_data == 32'd0))
        else $error("x0 read as non-zero");
      a_x0_fwd: assert ((fwd_a_sel == 2'b00 || idex_rs1_addr_q != 5'd0) &&
                        (fwd_b_sel == 2'b00 || idex_rs2_addr_q != 5'd0))
        else $error("forwarding into x0");

      // 2. A misaligned instruction never retires
      a_retire_aligned: assert (!memwb_valid_q || memwb_pc4_q[1:0] == 2'b00)
        else $error("misaligned PC retired");

      // 3. A stall holds PC and IF/ID, and inserts a bubble into EX
      a_stall_holds: assert (!chk_stall_q || (if_pc == chk_if_pc_q &&
                             ifid_pc_q == chk_ifid_pc_q &&
                             ifid_instr_q == chk_ifid_instr_q && !idex_valid_q))
        else $error("stall did not hold the front of the pipeline");

      // 4. Squashed instructions cannot write registers or memory
      a_flush_front: assert (!chk_redirect_q || (!ifid_valid_q && !idex_valid_q))
        else $error("instruction survived a flush");
      a_bubble_safe: assert (idex_valid_q ||
                             (!idex_ctrl_q.reg_write && !idex_ctrl_q.mem_write))
        else $error("bubble can write state");
      a_trap_squash: assert (!chk_trap_q || (!exmem_valid_q && !memwb_valid_q))
        else $error("instruction survived a trap");

      // 5. A trap redirects to the handler in the next cycle
      a_trap_redirect: assert (!chk_trap_q || if_pc == TRAP_VECTOR)
        else $error("trap did not redirect to TRAP_VECTOR");
    end
  end

endmodule : core_top
