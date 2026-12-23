// ============================================================
// tb_core.sv — Verilator 5+ self-checking testbench harness.
//
// Loads a .hex program into instruction memory, dumps waveforms
// to dump.vcd, writes retirement traces to retire_log.txt, and
// halts cleanly when EBREAK retires (or after MAX_CYCLES).
//
// Log format (matches sw/golden_model.py):
//   <pc_hex> R <rd_dec> <wdata_hex>          (reg writes, rd != 0)
//   <pc_hex> M <addr_hex> <data_hex> <size>  (stores)
// ============================================================
`timescale 1ns/1ps

module tb_core;

  logic clk   = 1'b0;
  logic rst_n = 1'b0;

  logic vm_enable = 1'b0;

  core_top dut (
      .clk      (clk),
      .rst_n    (rst_n),
      .vm_enable(vm_enable)
  );

  // ---- Phase 3b: load the page table into data memory ----
  // Identity map by default; +PT=<file> loads a custom table.
  string       pt_file;
  logic [31:0] pt [0:63];

  initial begin
    if ($test$plusargs("VM")) begin
      vm_enable = 1'b1;
      for (int i = 0; i < 64; i++) pt[i] = (32'(i) << 8) | ((i == 63) ? 32'h3 : 32'h7);
      if ($value$plusargs("PT=%s", pt_file)) $readmemh(pt_file, pt);
      #1;
      for (int i = 0; i < 64; i++)
        for (int b = 0; b < 4; b++)
`ifdef NO_CACHE
          dut.mem_stage_inst.g_nocache.dmem_inst.mem[32'h3F00 + 4*i + b] = pt[i][8*b +: 8];
`else
          dut.mem_stage_inst.g_cache.backend_inst.dmem_inst.mem[32'h3F00 + 4*i + b] = pt[i][8*b +: 8];
`endif
    end
  end

  always #5 clk <= ~clk;

  integer trace_fd;
  string  program_hex;
  int     max_cycles;
  int     cycle_count = 0;

  // ---- Phase 2b statistics ----
  int unsigned n_retired;
  int unsigned n_branches;
  int unsigned n_mispredict;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      n_retired    <= 0;
      n_branches   <= 0;
      n_mispredict <= 0;
    end else begin
      if (dut.memwb_valid_q) n_retired <= n_retired + 1;
      if (dut.idex_valid_q && dut.idex_ctrl_q.is_branch && !dut.trap_taken_mem) begin
        n_branches <= n_branches + 1;
        // misprediction = EX found the fetch-stage guess was wrong
        if (dut.mispredict_ex) n_mispredict <= n_mispredict + 1;
      end
    end
  end

  // ---- Trap checks (enabled by +EXPECT_TRAPS=n) ----
  int          n_traps = 0;
  logic        await_handler = 1'b0;
  logic [31:0] handler_pc = 32'd0;

  always @(posedge clk) begin
    if (rst_n) begin
      if (dut.trap_pulse_q) begin
        n_traps++;
        await_handler <= 1'b1;
      end else if (await_handler && dut.memwb_valid_q) begin
        handler_pc    <= dut.memwb_pc4_q - 32'd4;  // first retire after the trap
        await_handler <= 1'b0;
      end
    end
  end

  task automatic check_traps();
    int          exp_traps;
    logic [31:0] exp_mepc, exp_mcause;
    bit          ok;
    if (!$value$plusargs("EXPECT_TRAPS=%d", exp_traps)) return;
    ok = (n_traps == exp_traps);
    if (exp_traps > 0) begin
      if (!$value$plusargs("EXPECT_MEPC=%h", exp_mepc))     ok = 0;
      if (!$value$plusargs("EXPECT_MCAUSE=%d", exp_mcause)) ok = 0;
      ok = ok && (dut.mepc_q === exp_mepc) && (dut.mcause_q === exp_mcause)
              && (handler_pc === 32'h0000_0100);
    end
    $display("TRAPCHECK %s traps=%0d mepc=0x%08h mcause=%0d handler=0x%08h",
             ok ? "PASS" : "FAIL", n_traps, dut.mepc_q, dut.mcause_q, handler_pc);
  endtask

  initial begin
    if (!$value$plusargs("PROGRAM=%s", program_hex))
      program_hex = "tb/programs/sample_hazards.hex";
    if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
      max_cycles = 1000;

    $dumpfile("dump.vcd");
    $dumpvars(0, tb_core);

    $readmemh(program_hex, dut.if_stage_inst.imem_inst.mem);

    trace_fd = $fopen("retire_log.txt", "w");
    if (trace_fd == 0) begin
      $fatal(1, "ERROR: could not open retire_log.txt for writing");
    end

    rst_n = 1'b0;
    repeat (2) @(posedge clk);
    rst_n = 1'b1;

    while (cycle_count < max_cycles) begin
      @(posedge clk);
      cycle_count++;
    end

    $fclose(trace_fd);
    $display("tb_core: reached MAX_CYCLES (%0d) on %s", max_cycles, program_hex);
    $finish;
  end

  logic [31:0] retire_pc;
  assign retire_pc = dut.memwb_pc4_q - 32'd4;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      // Held in reset: no trace logging
    end else if (dut.memwb_valid_q) begin
      if (dut.memwb_ctrl_q.is_ebreak) begin
        $fclose(trace_fd);
        $display("tb_core: EBREAK retired at PC=0x%08h after %0d cycles (%s)",
                 retire_pc, cycle_count, program_hex);
        $display("STATS: cycles=%0d retired=%0d CPI=%f branches=%0d mispredicts=%0d rate=%f",
                 cycle_count, n_retired + 1, real'(cycle_count) / real'(n_retired + 1),
                 n_branches, n_mispredict,
                 (n_branches == 0) ? 0.0 : real'(n_mispredict) / real'(n_branches));
        check_traps();
        $finish;
      end else if (dut.memwb_ctrl_q.reg_write && (dut.memwb_rd_addr_q != 5'd0)) begin
        $fdisplay(trace_fd, "%08h R %0d %08h",
                  retire_pc, dut.memwb_rd_addr_q, dut.memwb_wb_data_q);
      end else if (dut.memwb_ctrl_q.mem_write) begin
        $fdisplay(trace_fd, "%08h M %08h %08h %0d",
                  retire_pc, dut.memwb_store_addr_q, dut.memwb_store_data_q,
                  dut.memwb_ctrl_q.mem_size);
      end
    end
  end

endmodule : tb_core
