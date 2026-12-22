// ============================================================
// branch_predictor.sv — PHASE 2b: 2-bit saturating-counter BHT + BTB
// ------------------------------------------------------------
// BHT : one 2-bit counter per entry (0,1 = predict not taken,
//       2,3 = predict taken). Reset to 1 (weakly not taken) so the
//       core starts out behaving like the static predictor.
// BTB : valid bit + tag + target address per entry. Indexed by
//       PC[IDX_W+1:2]; the tag is the remaining upper PC bits, so a
//       hit means "this exact PC was a taken branch/JAL before".
//
// Predict : combinational lookup on fetch_pc (used in IF).
// Update  : synchronous, driven from EX when a branch/JAL resolves.
// ============================================================
module branch_predictor #(
    parameter int ENTRIES = 64
) (
    input  logic        clk,
    input  logic        rst_n,

    // Fetch-stage prediction query
    input  logic [31:0] fetch_pc,
    output logic        pred_taken,
    output logic [31:0] pred_target,

    // Execute-stage resolution update
    input  logic        update_en,
    input  logic [31:0] update_pc,
    input  logic        update_taken,
    input  logic [31:0] update_target
);

  localparam int IDX_W = $clog2(ENTRIES);   // 6 for 64 entries
  localparam int TAG_W = 32 - 2 - IDX_W;    // 24 for 64 entries

  logic [1:0]       bht     [ENTRIES];      // 2-bit saturating counters
  logic             btb_v   [ENTRIES];      // entry valid
  logic [TAG_W-1:0] btb_tag [ENTRIES];      // upper PC bits (which branch owns the entry)
  logic [31:0]      btb_tgt [ENTRIES];      // jump target

  logic [IDX_W-1:0] fetch_idx, upd_idx;
  logic [TAG_W-1:0] fetch_tag, upd_tag;

  assign fetch_idx = fetch_pc[IDX_W+1:2];
  assign fetch_tag = fetch_pc[31:IDX_W+2];
  assign upd_idx   = update_pc[IDX_W+1:2];
  assign upd_tag   = update_pc[31:IDX_W+2];

  // ---------------- Predict (combinational) ----------------
  logic btb_hit;
  assign btb_hit = btb_v[fetch_idx] && (btb_tag[fetch_idx] == fetch_tag);

  assign pred_taken  = btb_hit && bht[fetch_idx][1];   // counter >= 2
  assign pred_target = pred_taken ? btb_tgt[fetch_idx] : (fetch_pc + 32'd4);

  // ---------------- Update (at the clock edge) ----------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int i = 0; i < ENTRIES; i++) begin
        bht[i]     <= 2'b01;                // weakly not taken
        btb_v[i]   <= 1'b0;
        btb_tag[i] <= '0;
        btb_tgt[i] <= 32'd0;
      end
    end else if (update_en) begin
      if (update_taken) begin
        if (bht[upd_idx] != 2'b11) bht[upd_idx] <= bht[upd_idx] + 2'b01;
        btb_v[upd_idx]   <= 1'b1;
        btb_tag[upd_idx] <= upd_tag;
        btb_tgt[upd_idx] <= update_target;
      end else begin
        if (bht[upd_idx] != 2'b00) bht[upd_idx] <= bht[upd_idx] - 2'b01;
      end
    end
  end

endmodule : branch_predictor
