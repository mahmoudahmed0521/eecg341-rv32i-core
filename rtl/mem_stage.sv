// ============================================================
// mem_stage.sv — Data memory stage with direct-mapped data cache.
//
//   * USE_CACHE = 1 (default): rtl/cache.sv sits in front of the
//     backing memory (cache_mem_backend -> dmem). Loads/stores that
//     are not ready raise mem_stall, which core_top uses to freeze
//     the pipeline until the cache completes the request.
//   * Build with +define+NO_CACHE to get the original direct-dmem
//     behaviour (mem_stall tied to 0) for A/B comparison.
//
// The cache returns the aligned 32-bit word; byte/half selection and
// sign/zero extension are done here (dmem used to do it internally).
// Backing-memory latency (extra cycles per beat) is set with
//   +define+CACHE_MEM_LATENCY=<n>   (default 2)
//
// Phase 3b: with vm_enable = 1 the address is translated by the TLB first.
// ============================================================
`ifndef CACHE_MEM_LATENCY
`define CACHE_MEM_LATENCY 2
`endif

module mem_stage import rv32i_pkg::*; (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,
    input  logic        vm_enable,
    /* verilator lint_off UNUSEDSIGNAL */
    input  ctrl_t       ctrl,         // only mem_read/mem_write/mem_size/mem_unsigned used
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [31:0] alu_result,   // Byte address
    input  logic [31:0] store_data,
    output logic [31:0] mem_rdata,
    output logic        mem_stall,    // 1 = request not complete yet
    output logic        page_fault
);

`ifdef NO_CACHE
  localparam bit USE_CACHE = 1'b0;
`else
  localparam bit USE_CACHE = 1'b1;
`endif

  // ---------------- address translation ----------------
  localparam int          PAGE_BITS   = 8;
  localparam int          TLB_ENTRIES = 8;
  localparam int          PT_ENTRIES  = 64;
  localparam logic [31:0] PT_BASE     = 32'h0000_3F00;

  logic        access, tlb_hit, perm_r, perm_w, perm_ok;
  logic        translate_ok, perm_fault;
  logic        ptw_start, ptw_idle, ptw_fault;
  logic        ptw_req_valid, ptw_resp_ready;
  logic [31:0] ptw_req_addr, ptw_rdata;
  logic [31:0] tlb_paddr, paddr;
  logic        refill_en, refill_r, refill_w;
  logic [31-PAGE_BITS:0] refill_vpn, refill_ppn;

  assign access       = valid && (ctrl.mem_read || ctrl.mem_write);
  assign perm_ok      = ctrl.mem_write ? perm_w : perm_r;
  assign translate_ok = !vm_enable || (tlb_hit && perm_ok);
  assign perm_fault   = vm_enable && tlb_hit && !perm_ok;
  assign ptw_start    = vm_enable && access && !tlb_hit && ptw_idle;
  assign page_fault   = perm_fault || ptw_fault;
  assign paddr        = vm_enable ? tlb_paddr : alu_result;

  tlb #(.ENTRIES(TLB_ENTRIES), .PAGE_BITS(PAGE_BITS)) tlb_inst (
      .clk          (clk),
      .rst_n        (rst_n),
      .lookup_valid (vm_enable && access),
      .vaddr        (alu_result),
      .tlb_hit      (tlb_hit),
      .paddr        (tlb_paddr),
      .perm_r       (perm_r),
      .perm_w       (perm_w),
      .refill_en    (refill_en),
      .refill_vpn   (refill_vpn),
      .refill_ppn   (refill_ppn),
      .refill_r     (refill_r),
      .refill_w     (refill_w)
  );

  ptw #(.PAGE_BITS(PAGE_BITS), .PT_ENTRIES(PT_ENTRIES), .PT_BASE(PT_BASE)) ptw_inst (
      .clk            (clk),
      .rst_n          (rst_n),
      .start          (ptw_start),
      .is_store       (ctrl.mem_write),
      .vaddr          (alu_result),
      .idle           (ptw_idle),
      .fault          (ptw_fault),
      .mem_req_valid  (ptw_req_valid),
      .mem_req_addr   (ptw_req_addr),
      .mem_resp_ready (ptw_resp_ready),
      .mem_resp_rdata (ptw_rdata),
      .refill_en      (refill_en),
      .refill_vpn     (refill_vpn),
      .refill_ppn     (refill_ppn),
      .refill_r       (refill_r),
      .refill_w       (refill_w)
  );

  // ---- TLB statistics (+tlb_stats), one count per completed access ----
  logic        walked_q;
  int unsigned n_translations, n_tlb_miss, n_page_fault;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      walked_q       <= 1'b0;
      n_translations <= 0;
      n_tlb_miss     <= 0;
      n_page_fault   <= 0;
    end else begin
      if (ptw_start) walked_q <= 1'b1;
      if (vm_enable && access && !mem_stall) begin
        walked_q       <= 1'b0;
        n_translations <= n_translations + 1;
        if (walked_q)   n_tlb_miss   <= n_tlb_miss + 1;
        if (page_fault) n_page_fault <= n_page_fault + 1;
      end
    end
  end

  final begin
    if ($test$plusargs("tlb_stats"))
      $display("tlb_stats: translations=%0d hits=%0d misses=%0d faults=%0d hit_rate=%0.2f%%",
               n_translations, n_translations - n_tlb_miss, n_tlb_miss, n_page_fault,
               (n_translations == 0) ? 0.0 :
               100.0 * real'(n_translations - n_tlb_miss) / real'(n_translations));
  end

  generate
    if (USE_CACHE) begin : g_cache

      logic        req_valid;
      logic        resp_ready;
      logic [31:0] resp_rdata;

      logic        mem_req_valid, mem_req_we;
      logic [31:0] mem_req_addr, mem_req_wdata, mem_resp_rdata;
      logic        mem_resp_ready;

      assign req_valid = access && translate_ok;
      assign mem_stall = access && !page_fault && (!translate_ok || !resp_ready);

      // The walker and the cache share the backing memory.
      logic        bk_valid, bk_we;
      logic [31:0] bk_addr;
      assign bk_valid       = ptw_req_valid || mem_req_valid;
      assign bk_we          = !ptw_req_valid && mem_req_we;
      assign bk_addr        = ptw_req_valid ? ptw_req_addr : mem_req_addr;
      assign ptw_resp_ready = ptw_req_valid && mem_resp_ready;
      assign ptw_rdata      = mem_resp_rdata;

      cache #(
          .NUM_SETS  (16),
          .BLOCK_SIZE(16),
          .ASSOC     (1)
      ) cache_inst (
          .clk           (clk),
          .rst_n         (rst_n),
          .req_valid     (req_valid),
          .req_we        (ctrl.mem_write),
          .req_addr      (paddr),
          .req_wdata     (store_data),
          .req_size      (ctrl.mem_size),
          .resp_rdata    (resp_rdata),
          .resp_ready    (resp_ready),
          .mem_req_valid (mem_req_valid),
          .mem_req_we    (mem_req_we),
          .mem_req_addr  (mem_req_addr),
          .mem_req_wdata (mem_req_wdata),
          .mem_resp_rdata(mem_resp_rdata),
          .mem_resp_ready(mem_resp_ready)
      );

      cache_mem_backend #(
          .BYTES  (16384),
          .LATENCY(`CACHE_MEM_LATENCY)
      ) backend_inst (
          .clk           (clk),
          .rst_n         (rst_n),
          .mem_req_valid (bk_valid),
          .mem_req_we    (bk_we),
          .mem_req_addr  (bk_addr),
          .mem_req_wdata (mem_req_wdata),
          .mem_resp_rdata(mem_resp_rdata),
          .mem_resp_ready(mem_resp_ready)
      );

      // Load data: select the addressed byte/halfword out of the word,
      // then sign- or zero-extend (same results dmem used to produce).
      /* verilator lint_off UNUSEDSIGNAL */
      logic [31:0] shifted;       // only bits [15:0] are consumed
      /* verilator lint_on UNUSEDSIGNAL */
      assign shifted = resp_rdata >> {alu_result[1:0], 3'b000};

      always_comb begin
        unique case (ctrl.mem_size)
          2'b00:   mem_rdata = ctrl.mem_unsigned ? {24'd0, shifted[7:0]}
                                                 : {{24{shifted[7]}},  shifted[7:0]};
          2'b01:   mem_rdata = ctrl.mem_unsigned ? {16'd0, shifted[15:0]}
                                                 : {{16{shifted[15]}}, shifted[15:0]};
          default: mem_rdata = resp_rdata;
        endcase
      end

      // Optional hit/miss report at the end of simulation (+cache_stats)
      final begin
        if ($test$plusargs("cache_stats")) begin
          $display("cache_stats: rd_hit=%0d rd_miss=%0d wr_hit=%0d wr_miss=%0d hit_rate=%0.2f%%",
                   cache_inst.rd_hit_count, cache_inst.rd_miss_count,
                   cache_inst.wr_hit_count, cache_inst.wr_miss_count,
                   ((cache_inst.hit_count + cache_inst.miss_count) == 0) ? 0.0 :
                   100.0 * real'(cache_inst.hit_count) /
                   real'(cache_inst.hit_count + cache_inst.miss_count));
        end
      end

    end else begin : g_nocache

      logic [31:0] dmem_rdata;
      assign mem_stall      = access && !page_fault && !translate_ok;
      assign ptw_resp_ready = ptw_req_valid;
      assign ptw_rdata      = dmem_rdata;
      assign mem_rdata      = dmem_rdata;

      dmem #(.BYTES(16384)) dmem_inst (
          .clk        (clk),
          .addr       (ptw_req_valid ? ptw_req_addr : paddr),
          .wdata      (store_data),
          .we         (access && translate_ok && ctrl.mem_write),
          .size       (ptw_req_valid ? 2'b10 : ctrl.mem_size),
          .is_unsigned(ctrl.mem_unsigned),
          .rdata      (dmem_rdata)
      );

    end
  endgenerate

endmodule : mem_stage
