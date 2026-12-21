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
// ============================================================
`ifndef CACHE_MEM_LATENCY
`define CACHE_MEM_LATENCY 2
`endif

module mem_stage import rv32i_pkg::*; (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        valid,
    /* verilator lint_off UNUSEDSIGNAL */
    input  ctrl_t       ctrl,         // only mem_read/mem_write/mem_size/mem_unsigned used
    /* verilator lint_on UNUSEDSIGNAL */
    input  logic [31:0] alu_result,   // Byte address
    input  logic [31:0] store_data,
    output logic [31:0] mem_rdata,
    output logic        mem_stall     // 1 = request not complete yet
);

`ifdef NO_CACHE
  localparam bit USE_CACHE = 1'b0;
`else
  localparam bit USE_CACHE = 1'b1;
`endif

  generate
    if (USE_CACHE) begin : g_cache

      logic        req_valid;
      logic        resp_ready;
      logic [31:0] resp_rdata;

      logic        mem_req_valid, mem_req_we;
      logic [31:0] mem_req_addr, mem_req_wdata, mem_resp_rdata;
      logic        mem_resp_ready;

      assign req_valid = valid && (ctrl.mem_read || ctrl.mem_write);
      assign mem_stall = req_valid && !resp_ready;

      cache #(
          .NUM_SETS  (16),
          .BLOCK_SIZE(16),
          .ASSOC     (1)
      ) cache_inst (
          .clk           (clk),
          .rst_n         (rst_n),
          .req_valid     (req_valid),
          .req_we        (ctrl.mem_write),
          .req_addr      (alu_result),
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
          .mem_req_valid (mem_req_valid),
          .mem_req_we    (mem_req_we),
          .mem_req_addr  (mem_req_addr),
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

      assign mem_stall = 1'b0;

      dmem #(.BYTES(16384)) dmem_inst (
          .clk        (clk),
          .addr       (alu_result),
          .wdata      (store_data),
          .we         (valid && ctrl.mem_write),
          .size       (ctrl.mem_size),
          .is_unsigned(ctrl.mem_unsigned),
          .rdata      (mem_rdata)
      );

      /* verilator lint_off UNUSEDSIGNAL */
      logic rst_n_unused;
      assign rst_n_unused = rst_n;
      /* verilator lint_on UNUSEDSIGNAL */

    end
  endgenerate

endmodule : mem_stage
