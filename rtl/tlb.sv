// Fully associative TLB with FIFO replacement. Permissions are checked outside.
module tlb #(
    parameter int ENTRIES   = 8,
    parameter int PAGE_BITS = 8    // 256-byte pages
) (
    input  logic        clk,
    input  logic        rst_n,

    input  logic        lookup_valid,
    input  logic [31:0] vaddr,
    output logic        tlb_hit,
    output logic [31:0] paddr,
    output logic        perm_r,
    output logic        perm_w,

    input  logic                  refill_en,
    input  logic [31-PAGE_BITS:0] refill_vpn,
    input  logic [31-PAGE_BITS:0] refill_ppn,
    input  logic                  refill_r,
    input  logic                  refill_w
);

  localparam int VPN_W = 32 - PAGE_BITS;
  localparam int PTR_W = $clog2(ENTRIES);

  logic [ENTRIES-1:0] valid_q, r_q, w_q;
  logic [VPN_W-1:0]   vpn_q [ENTRIES];
  logic [VPN_W-1:0]   ppn_q [ENTRIES];
  logic [PTR_W-1:0]   victim_q;

  logic [ENTRIES-1:0] match;
  logic [VPN_W-1:0]   hit_ppn;

  always_comb begin
    hit_ppn = '0;
    perm_r  = 1'b0;
    perm_w  = 1'b0;
    for (int i = 0; i < ENTRIES; i++) begin
      match[i] = valid_q[i] && (vpn_q[i] == vaddr[31:PAGE_BITS]);
      if (match[i]) begin
        hit_ppn = ppn_q[i];
        perm_r  = r_q[i];
        perm_w  = w_q[i];
      end
    end
  end

  assign tlb_hit = lookup_valid && (|match);
  assign paddr   = {hit_ppn, vaddr[PAGE_BITS-1:0]};

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      valid_q  <= '0;
      r_q      <= '0;
      w_q      <= '0;
      victim_q <= '0;
      for (int i = 0; i < ENTRIES; i++) begin
        vpn_q[i] <= '0;
        ppn_q[i] <= '0;
      end
    end else if (refill_en) begin
      valid_q[victim_q] <= 1'b1;
      vpn_q[victim_q]   <= refill_vpn;
      ppn_q[victim_q]   <= refill_ppn;
      r_q[victim_q]     <= refill_r;
      w_q[victim_q]     <= refill_w;
      victim_q <= (victim_q == PTR_W'(ENTRIES - 1)) ? '0 : victim_q + 1'b1;
    end
  end

  always_ff @(posedge clk) begin
    if (rst_n && lookup_valid)
      a_tlb_unique: assert ($onehot0(match)) else $error("TLB: duplicate entries");
  end

endmodule : tlb
