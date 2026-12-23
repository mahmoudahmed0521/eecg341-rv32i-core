// ============================================================
// core_top.sv — 5-stage in-order RV32I pipeline top level.
//
// Phase 2a: conditional branches and precise exceptions
// (instruction misaligned, illegal, ECALL, misaligned
// load/store) with flush and redirect to TRAP_VECTOR.
// Phase 2b: BHT + BTB branch prediction.
// Phase 3:  the data cache can stall the MEM stage (mem_stall).
//           On a stall IF, ID, EX and EX/MEM freeze, MEM/WB
//           receives a bubble, and redirects and predictor
//           updates wait until the instruction advances.
//
// Retirement is observed by tb/tb_core.sv via hierarchical
// references into the MEM/WB registers (memwb_*_q). Do not
// rename those signals without updating tb/tb_core.sv.
// ============================================================
module core_top import rv32i_pkg::*; #(
    parameter logic [31:0] TRAP_VECTOR = 32'h0000_0100
) (
    input logic clk,
    input logic rst_n,
    input logic vm_enable
);

  // ================= IF =================
  logic [31:0] if_pc, if_instr;
  logic        stall_if, stall_id, bubble_ex;
  logic        ex_jump_taken;
  logic        jump_taken_ex;
  logic [31:0] jump_target_ex;
  logic        mem_stall;            // MEM stage (cache) not ready
  logic        trap_taken_mem;
  logic        pc_redirect;
  logic [31:0] pc_redirect_target;
  logic        pred_taken_if;        // Phase 2b: prediction for the PC being fetched
  logic [31:0] pred_target_if;
  logic        mispredict_ex;        // Phase 2b: EX found the fetch guess was wrong
  logic [31:0] redirect_target_ex;   // Phase 2b: correct next PC after a misprediction

  // Trap in MEM has higher priority than a misprediction found in EX
  assign pc_redirect        = (trap_taken_mem || mispredict_ex) && !mem_stall;
  assign pc_redirect_target = trap_taken_mem ? TRAP_VECTOR : redirect_target_ex;

  if_stage if_stage_inst (
      .clk           (clk),
      .rst_n         (rst_n),
      .stall         ((stall_if || mem_stall) && !pc_redirect),
      .pc_sel_jump   (pc_redirect),
      .pc_jump_target(pc_redirect_target),
      .pred_taken    (pred_taken_if),
      .pred_target   (pred_target_if),
      .pc_out        (if_pc),
      .instr_out     (if_instr)
  );

  // ============== IF/ID register ==============
  logic        ifid_valid_q;
  logic [31:0] ifid_pc_q, ifid_instr_q;
  logic        ifid_pred_taken_q;
  logic [31:0] ifid_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ifid_valid_q       <= 1'b0;
      ifid_pc_q          <= 32'd0;
      ifid_instr_q       <= 32'h0000_0013; // NOP
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (pc_redirect) begin
      ifid_valid_q       <= 1'b0;
      ifid_pc_q          <= 32'd0;
      ifid_instr_q       <= 32'h0000_0013;
      ifid_pred_taken_q  <= 1'b0;
      ifid_pred_target_q <= 32'd0;
    end else if (!stall_id && !mem_stall) begin
      ifid_valid_q       <= 1'b1;
      ifid_pc_q          <= if_pc;
      ifid_instr_q       <= if_instr;
      ifid_pred_taken_q  <= pred_taken_if;
      ifid_pred_target_q <= pred_target_if;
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
  logic        idex_pred_taken_q;
  logic [31:0] idex_pred_target_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idex_valid_q       <= 1'b0;
      idex_ctrl_q        <= '0;
      idex_pc_q          <= 32'd0;
      idex_rs1_q         <= 32'd0;
      idex_rs2_q         <= 32'd0;
      idex_imm_q         <= 32'd0;
      idex_rs1_addr_q    <= 5'd0;
      idex_rs2_addr_q    <= 5'd0;
      idex_rd_addr_q     <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else if (mem_stall) begin
      // frozen: hold ID/EX while the MEM stage is waiting
      idex_valid_q       <= idex_valid_q;
    end else if (pc_redirect || bubble_ex) begin
      idex_valid_q       <= 1'b0;
      idex_ctrl_q        <= '0;
      idex_pc_q          <= 32'd0;
      idex_rs1_q         <= 32'd0;
      idex_rs2_q         <= 32'd0;
      idex_imm_q         <= 32'd0;
      idex_rs1_addr_q    <= 5'd0;
      idex_rs2_addr_q    <= 5'd0;
      idex_rd_addr_q     <= 5'd0;
      idex_pred_taken_q  <= 1'b0;
      idex_pred_target_q <= 32'd0;
    end else begin
      idex_valid_q       <= ifid_valid_q;
      idex_ctrl_q        <= ifid_valid_q ? id_ctrl : '0;
      idex_pc_q          <= ifid_pc_q;
      idex_rs1_q         <= id_rs1_data;
      idex_rs2_q         <= id_rs2_data;
      idex_imm_q         <= id_imm;
      idex_rs1_addr_q    <= id_rs1_addr;
      idex_rs2_addr_q    <= id_rs2_addr;
      idex_rd_addr_q     <= id_rd_addr;
      idex_pred_taken_q  <= ifid_pred_taken_q;
      idex_pred_target_q <= ifid_pred_target_q;
    end
  end

  // ================= EX =================
  logic [31:0] ex_alu_result, ex_store_data;
  logic [1:0]  fwd_a_sel, fwd_b_sel;
  logic [31:0] exmem_alu_result_q, exmem_pc4_q, exmem_fwd_data, memwb_wb_data_q;
  ctrl_t       exmem_ctrl_q;

  // Last-retired register write. While the MEM stage stalls, MEM/WB turns
  // into a bubble after one cycle, but an instruction frozen in EX may still
  // depend on that write through a stale ID/EX operand. This holder keeps
  // the most recent retired write available to the forwarding logic.
  logic        wbh_we_q;
  logic [4:0]  wbh_rd_q;
  logic [31:0] wbh_data_q;
  logic        memwb_writes_reg;
  logic        fwd_wb_we;
  logic [4:0]  fwd_wb_rd;
  logic [31:0] fwd_wb_data;

  assign memwb_writes_reg = memwb_valid_q && memwb_ctrl_q.reg_write &&
                            (memwb_rd_addr_q != 5'd0);
  assign fwd_wb_we   = memwb_writes_reg ? 1'b1             : wbh_we_q;
  assign fwd_wb_rd   = memwb_writes_reg ? memwb_rd_addr_q  : wbh_rd_q;
  assign fwd_wb_data = memwb_writes_reg ? memwb_wb_data_q  : wbh_data_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wbh_we_q   <= 1'b0;
      wbh_rd_q   <= 5'd0;
      wbh_data_q <= 32'd0;
    end else if (memwb_writes_reg) begin
      wbh_we_q   <= 1'b1;
      wbh_rd_q   <= memwb_rd_addr_q;
      wbh_data_q <= memwb_wb_data_q;
    end
  end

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
      .fwd_memwb_data(fwd_wb_data),
      .alu_result    (ex_alu_result),
      .store_data    (ex_store_data),
      .jump_target   (jump_target_ex),
      .jump_taken    (ex_jump_taken)
  );

  assign jump_taken_ex = idex_valid_q && ex_jump_taken;

  // ---- Phase 2b: compare what fetch guessed with what really happens ----
  // A mismatch in direction OR target means the instructions fetched after
  // this one are on the wrong path: flush them and restart at the right PC.
  logic [31:0] ex_actual_next, ex_pred_next;
  assign ex_actual_next     = ex_jump_taken ? jump_target_ex : (idex_pc_q + 32'd4);
  assign ex_pred_next       = idex_pred_taken_q ? idex_pred_target_q : (idex_pc_q + 32'd4);
  assign mispredict_ex      = idex_valid_q && (ex_actual_next != ex_pred_next);
  assign redirect_target_ex = ex_actual_next;

  // ---- Phase 2b: branch predictor (BHT + BTB) ----
  // Train only on real (non-squashed) branches and JAL, once, on the cycle
  // the instruction leaves EX. JALR is not trained.
  logic bp_update_en;
  assign bp_update_en = idex_valid_q && !trap_taken_mem && !mem_stall &&
                        (idex_ctrl_q.is_branch ||
                         (idex_ctrl_q.is_jump && idex_ctrl_q.opa_sel == OP_A_PC));

  branch_predictor #(.ENTRIES(64)) branch_predictor_inst (
      .clk          (clk),
      .rst_n        (rst_n),
      .fetch_pc     (if_pc),
      .pred_taken   (pred_taken_if),
      .pred_target  (pred_target_if),
      .update_en    (bp_update_en),
      .update_pc    (idex_pc_q),
      .update_taken (ex_jump_taken),
      .update_target(jump_target_ex)
  );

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
    end else if (!mem_stall) begin
      if (trap_taken_mem) begin
        // Squash the younger instruction that was in EX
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
  end

  // ================= MEM & Precise Exceptions =================
  logic        exc_instr_misalign_mem;
  logic        exc_illegal_mem;
  logic        exc_ecall_mem;
  logic        exc_load_misalign_mem;
  logic        exc_store_misalign_mem;
  logic        mem_misalign_addr;
  logic        early_trap_mem;
  logic        page_fault_mem;
  logic [31:0] trap_cause_mem;
  logic        mem_stage_valid;
  ctrl_t       mem_stage_ctrl;
  logic [31:0] mem_rdata;

  // Standard RISC-V mcause codes:
  //   0 = instruction address misaligned
  //   2 = illegal instruction
  //   4 = load address misaligned
  //   6 = store address misaligned
  //  13 = load page fault
  //  15 = store page fault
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

    early_trap_mem = exc_instr_misalign_mem ||
                     exc_illegal_mem        ||
                     exc_ecall_mem          ||
                     exc_load_misalign_mem  ||
                     exc_store_misalign_mem;
  end

  assign trap_taken_mem = early_trap_mem || page_fault_mem;

  always_comb begin

    if (exc_instr_misalign_mem)      trap_cause_mem = 32'd0;
    else if (exc_illegal_mem)        trap_cause_mem = 32'd2;
    else if (exc_ecall_mem)          trap_cause_mem = 32'd11;
    else if (exc_load_misalign_mem)  trap_cause_mem = 32'd4;
    else if (exc_store_misalign_mem) trap_cause_mem = 32'd6;
    else if (page_fault_mem)         trap_cause_mem = exmem_ctrl_q.mem_write ? 32'd15 : 32'd13;
    else                             trap_cause_mem = 32'd0;

    // Prevent a faulting store/load from reaching the cache
    mem_stage_valid = exmem_valid_q && !early_trap_mem;
    mem_stage_ctrl  = '0;
    if (!early_trap_mem) begin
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
      trap_pulse_q <= trap_taken_mem && !mem_stall;
      if (trap_taken_mem && !mem_stall) begin
        mepc_q   <= exmem_pc_q;
        mcause_q <= trap_cause_mem;
      end
    end
  end

  mem_stage mem_stage_inst (
      .clk       (clk),
      .rst_n     (rst_n),
      .valid     (mem_stage_valid),
      .vm_enable (vm_enable),
      .ctrl      (mem_stage_ctrl),
      .alu_result(exmem_alu_result_q),
      .store_data(exmem_store_data_q),
      .mem_rdata (mem_rdata),
      .mem_stall (mem_stall),
      .page_fault(page_fault_mem)
  );

  // ============== MEM/WB register ==============
  logic        memwb_valid_q;
  ctrl_t       memwb_ctrl_q;
  logic [31:0] memwb_alu_result_q, memwb_mem_rdata_q, memwb_pc4_q;
  logic [31:0] memwb_store_addr_q, memwb_store_data_q;
  logic [4:0]  memwb_rd_addr_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      memwb_valid_q      <= 1'b0;
      memwb_ctrl_q       <= '0;
      memwb_alu_result_q <= 32'd0;
      memwb_mem_rdata_q  <= 32'd0;
      memwb_pc4_q        <= 32'd0;
      memwb_rd_addr_q    <= 5'd0;
      memwb_store_addr_q <= 32'd0;
      memwb_store_data_q <= 32'd0;
    end else if (mem_stall || trap_taken_mem) begin
      // Stall: nothing retires yet. Trap: the faulting instruction never retires.
      memwb_valid_q      <= 1'b0;
      memwb_ctrl_q       <= '0;
      memwb_alu_result_q <= 32'd0;
      memwb_mem_rdata_q  <= 32'd0;
      memwb_pc4_q        <= 32'd0;
      memwb_rd_addr_q    <= 5'd0;
      memwb_store_addr_q <= 32'd0;
      memwb_store_data_q <= 32'd0;
    end else begin
      memwb_valid_q      <= exmem_valid_q;
      memwb_ctrl_q       <= exmem_ctrl_q;
      memwb_alu_result_q <= exmem_alu_result_q;
      memwb_mem_rdata_q  <= mem_rdata;
      memwb_pc4_q        <= exmem_pc4_q;
      memwb_rd_addr_q    <= exmem_rd_addr_q;
      memwb_store_addr_q <= exmem_alu_result_q;
      memwb_store_data_q <= exmem_store_data_q;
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
      .memwb_rd_addr  (fwd_wb_rd),
      .memwb_reg_write(fwd_wb_we),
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
      chk_stall_q      <= stall_id && !pc_redirect && !mem_stall;  // cache stall freezes ID/EX instead of bubbling
      chk_redirect_q   <= pc_redirect;
      chk_trap_q       <= trap_taken_mem && !mem_stall;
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

  // ============== Bonus: functional coverage (event counters) ==============
  // Each event is counted once per instruction/stall. Print with +cov_stats.
  // sw/run_coverage.py runs every program and writes docs/coverage_report.md.
  localparam int COV_N = 27;
  string          cov_name [COV_N];
  int unsigned    cov_q    [COV_N];
  logic [COV_N-1:0] cov_ev;
  logic [4:0]     cov_br_hist_q;   // a branch resolved in EX within the last 5 cycles
  logic           cov_ex, cov_br, cov_trap;
  int             cov_f3;

  initial begin
    cov_name[0]  = "fwd_exmem_a";      cov_name[1]  = "fwd_exmem_b";
    cov_name[2]  = "fwd_memwb_a";      cov_name[3]  = "fwd_memwb_b";
    cov_name[4]  = "fwd_priority_both"; cov_name[5] = "load_use_stall";
    cov_name[6]  = "x0_write_then_read";
    cov_name[7]  = "beq_taken";   cov_name[8]  = "bne_taken";
    cov_name[9]  = "blt_taken";   cov_name[10] = "bge_taken";
    cov_name[11] = "bltu_taken";  cov_name[12] = "bgeu_taken";
    cov_name[13] = "beq_not_taken";  cov_name[14] = "bne_not_taken";
    cov_name[15] = "blt_not_taken";  cov_name[16] = "bge_not_taken";
    cov_name[17] = "bltu_not_taken"; cov_name[18] = "bgeu_not_taken";
    cov_name[19] = "branch_pred_correct"; cov_name[20] = "branch_mispredict";
    cov_name[21] = "exc_ecall";   cov_name[22] = "exc_illegal";
    cov_name[23] = "exc_load_misalign"; cov_name[24] = "exc_store_misalign";
    cov_name[25] = "exc_instr_misalign"; cov_name[26] = "exc_right_after_branch";
  end

  always_comb begin
    cov_ex   = idex_valid_q && !mem_stall && !trap_taken_mem;
    cov_br   = cov_ex && idex_ctrl_q.is_branch;
    cov_trap = trap_taken_mem && !mem_stall;
    cov_ev   = '0;
    cov_f3   = 0;

    cov_ev[0] = cov_ex && (fwd_a_sel == 2'b01);
    cov_ev[1] = cov_ex && (fwd_b_sel == 2'b01);
    cov_ev[2] = cov_ex && (fwd_a_sel == 2'b10);
    cov_ev[3] = cov_ex && (fwd_b_sel == 2'b10);
    cov_ev[4] = cov_ex &&
                (exmem_valid_q && exmem_ctrl_q.reg_write && exmem_rd_addr_q != 5'd0) &&
                (memwb_valid_q && memwb_ctrl_q.reg_write && memwb_rd_addr_q != 5'd0) &&
                ((exmem_rd_addr_q == idex_rs1_addr_q && memwb_rd_addr_q == idex_rs1_addr_q) ||
                 (exmem_rd_addr_q == idex_rs2_addr_q && memwb_rd_addr_q == idex_rs2_addr_q));
    cov_ev[5] = stall_id && !mem_stall && !pc_redirect;
    cov_ev[6] = cov_ex && (idex_rs1_addr_q == 5'd0 || idex_rs2_addr_q == 5'd0) &&
                ((exmem_valid_q && exmem_ctrl_q.reg_write && exmem_rd_addr_q == 5'd0) ||
                 (memwb_valid_q && memwb_ctrl_q.reg_write && memwb_rd_addr_q == 5'd0));

    unique case (idex_ctrl_q.branch_funct3)
      3'b000: cov_f3 = 0;  3'b001: cov_f3 = 1;  3'b100: cov_f3 = 2;
      3'b101: cov_f3 = 3;  3'b110: cov_f3 = 4;  default: cov_f3 = 5;
    endcase
    if (cov_br) begin
      if (ex_jump_taken) cov_ev[7  + cov_f3] = 1'b1;
      else               cov_ev[13 + cov_f3] = 1'b1;
      cov_ev[19] = !mispredict_ex;
      cov_ev[20] =  mispredict_ex;
    end

    cov_ev[21] = cov_trap && (trap_cause_mem == 32'd11);
    cov_ev[22] = cov_trap && (trap_cause_mem == 32'd2);
    cov_ev[23] = cov_trap && (trap_cause_mem == 32'd4);
    cov_ev[24] = cov_trap && (trap_cause_mem == 32'd6);
    cov_ev[25] = cov_trap && exc_instr_misalign_mem;
    cov_ev[26] = cov_trap && (|cov_br_hist_q);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cov_br_hist_q <= 5'b0;
      for (int i = 0; i < COV_N; i++) cov_q[i] <= 0;
    end else begin
      cov_br_hist_q <= {cov_br_hist_q[3:0], cov_br};
      for (int i = 0; i < COV_N; i++) if (cov_ev[i]) cov_q[i] <= cov_q[i] + 1;
    end
  end

  final begin
    if ($test$plusargs("cov_stats")) begin
      $write("cov_stats:");
      for (int i = 0; i < COV_N; i++) $write(" %s=%0d", cov_name[i], cov_q[i]);
      $write("\n");
    end
  end

endmodule : core_top
