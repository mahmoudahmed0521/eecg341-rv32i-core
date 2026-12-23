// Single-level page table walker. PTE: [31:8] PPN, [2] W, [1] R, [0] V
module ptw #(
    parameter int          PAGE_BITS  = 8,
    parameter int          PT_ENTRIES = 64,
    parameter logic [31:0] PT_BASE    = 32'h0000_3F00
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        start,
    input  logic        is_store,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0] vaddr,
    /* verilator lint_on UNUSEDSIGNAL */
    output logic        idle,
    output logic        fault,

    output logic        mem_req_valid,
    output logic [31:0] mem_req_addr,
    input  logic        mem_resp_ready,
    /* verilator lint_off UNUSEDSIGNAL */
    input  logic [31:0] mem_resp_rdata,
    /* verilator lint_on UNUSEDSIGNAL */

    // TLB refill
    output logic                  refill_en,
    output logic [31-PAGE_BITS:0] refill_vpn,
    output logic [31-PAGE_BITS:0] refill_ppn,
    output logic                  refill_r,
    output logic                  refill_w
);

  typedef enum logic [1:0] { W_IDLE, W_READ, W_FAULT } state_t;
  state_t state_q;

  localparam int VPN_W = 32 - PAGE_BITS;

  logic [VPN_W-1:0] vpn_q;
  logic             store_q;
  logic             pte_ok;

  assign idle  = (state_q == W_IDLE);
  assign fault = (state_q == W_FAULT);

  assign mem_req_valid = (state_q == W_READ);
  assign mem_req_addr  = PT_BASE + (32'(vpn_q) << 2);

  assign pte_ok = mem_resp_rdata[0] &&
                  (store_q ? mem_resp_rdata[2] : mem_resp_rdata[1]);

  assign refill_en  = (state_q == W_READ) && mem_resp_ready && pte_ok;
  assign refill_vpn = vpn_q;
  assign refill_ppn = mem_resp_rdata[31:PAGE_BITS];
  assign refill_r   = mem_resp_rdata[1];
  assign refill_w   = mem_resp_rdata[2];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q <= W_IDLE;
      vpn_q   <= '0;
      store_q <= 1'b0;
    end else begin
      unique case (state_q)
        W_IDLE: if (start) begin
          vpn_q   <= vaddr[31:PAGE_BITS];
          store_q <= is_store;
          state_q <= (32'(vaddr[31:PAGE_BITS]) < 32'(PT_ENTRIES)) ? W_READ : W_FAULT;
        end
        W_READ:  if (mem_resp_ready) state_q <= pte_ok ? W_IDLE : W_FAULT;
        default: state_q <= W_IDLE;
      endcase
    end
  end

endmodule : ptw
