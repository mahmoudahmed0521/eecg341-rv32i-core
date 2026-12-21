// ============================================================
// cache_mem_backend.sv — Backing-memory adapter for cache.sv.
//
// Wraps the word-wide use of dmem with the cache's handshake:
//   * mem_resp_ready is high in the cycle the presented operation
//     completes, after LATENCY extra wait cycles per beat
//     (LATENCY = 0 -> completes in the same cycle it is presented).
//   * Reads are combinational on mem_req_addr (word access).
//   * Writes are full-word and commit on the clock edge that ends
//     the completing cycle.
// ============================================================
module cache_mem_backend #(
    parameter int BYTES   = 16384,
    parameter int LATENCY = 2
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        mem_req_valid,
    input  logic        mem_req_we,
    input  logic [31:0] mem_req_addr,
    input  logic [31:0] mem_req_wdata,
    output logic [31:0] mem_resp_rdata,
    output logic        mem_resp_ready
);

  localparam logic [7:0] LAT = 8'(LATENCY);

  logic [7:0] wait_q;

  assign mem_resp_ready = mem_req_valid && (wait_q == LAT);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)                            wait_q <= 8'd0;
    else if (!mem_req_valid || mem_resp_ready) wait_q <= 8'd0;
    else                                   wait_q <= wait_q + 8'd1;
  end

  dmem #(.BYTES(BYTES)) dmem_inst (
      .clk        (clk),
      .addr       (mem_req_addr),
      .wdata      (mem_req_wdata),
      .we         (mem_req_valid && mem_req_we && mem_resp_ready),
      .size       (2'b10),
      .is_unsigned(1'b0),
      .rdata      (mem_resp_rdata)
  );

endmodule : cache_mem_backend
