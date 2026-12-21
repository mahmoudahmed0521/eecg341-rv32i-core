// ============================================================================
// tb_cache.sv - self-checking testbench for the Phase-3 cache (fixed version)
// Clean with Verilator 5.020: -Wall -Wno-SYNCASYNCNET
// ============================================================================
/* verilator lint_off BLKSEQ */
/* verilator lint_off DECLFILENAME */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off WIDTHEXPAND */
/* verilator lint_off WIDTHTRUNC */
module tb_cache;

  // --------------------------------------------------------------------------
  // Configuration
  // --------------------------------------------------------------------------
  localparam int NUM_SETS       = 16;
  localparam int BLOCK_SIZE     = 16;
  localparam int WORDS_PER_LINE = BLOCK_SIZE / 4;
  localparam int MEM_SLOTS      = 16384;
  localparam int MAX_WAIT       = 1000;

  localparam logic [1:0] SZ_B = 2'b00;
  localparam logic [1:0] SZ_H = 2'b01;
  localparam logic [1:0] SZ_W = 2'b10;
  localparam logic [1:0] SZ_R = 2'b11;   // reserved size (treated as word)

  localparam logic [1:0] S_IDLE  = 2'd0;
  localparam logic [1:0] S_FILL  = 2'd1;
  localparam logic [1:0] S_WREAD = 2'd2;
  localparam logic [1:0] S_WMEM  = 2'd3;

  // --------------------------------------------------------------------------
  // Clock and DUT interface (ORIGINAL 8-PORT INTERFACE – UNCHANGED)
  // --------------------------------------------------------------------------
  logic clk = 1'b0;
  logic rst_n = 1'b1;

  logic        req_valid = 1'b0;
  logic        req_we    = 1'b0;
  logic [31:0] req_addr  = 32'd0;
  logic [31:0] req_wdata = 32'd0;
  logic [1:0]  req_size  = SZ_W;

  logic [31:0] resp_rdata;
  logic        resp_ready;

  logic        mem_req_valid;
  logic        mem_req_we;
  logic [31:0] mem_req_addr;
  logic [31:0] mem_req_wdata;
  logic [31:0] mem_resp_rdata;
  logic        mem_resp_ready;

  logic [1:0] dut_state;
  assign dut_state = dut.state;

  cache #(
    .NUM_SETS(NUM_SETS),
    .BLOCK_SIZE(BLOCK_SIZE),
    .ASSOC(1)
  ) dut (
    .clk             (clk),
    .rst_n           (rst_n),
    .req_valid       (req_valid),
    .req_we          (req_we),
    .req_addr        (req_addr),
    .req_wdata       (req_wdata),
    .req_size        (req_size),
    .resp_rdata      (resp_rdata),
    .resp_ready      (resp_ready),
    .mem_req_valid   (mem_req_valid),
    .mem_req_we      (mem_req_we),
    .mem_req_addr    (mem_req_addr),
    .mem_req_wdata   (mem_req_wdata),
    .mem_resp_rdata  (mem_resp_rdata),
    .mem_resp_ready  (mem_resp_ready)
  );

  initial forever #5 clk = ~clk;

  // --------------------------------------------------------------------------
  // Sparse backing memory and independent reference memory
  // --------------------------------------------------------------------------
  logic        mem_slot_valid [MEM_SLOTS];
  logic [29:0] mem_slot_addr  [MEM_SLOTS];
  logic [31:0] mem_slot_data  [MEM_SLOTS];

  logic        ref_slot_valid [MEM_SLOTS];
  logic [29:0] ref_slot_addr  [MEM_SLOTS];
  logic [31:0] ref_slot_data  [MEM_SLOTS];

  function automatic logic [31:0] memory_pattern(input logic [29:0] word_addr);
    logic [31:0] a;
    a = {2'b00, word_addr};
    memory_pattern = 32'hA500_0000 ^ (a * 32'h0000_9E37) ^ {a[13:0], a[29:14]};
  endfunction

  function automatic integer memory_hash(input logic [29:0] word_addr);
    logic [31:0] x;
    x = {2'b00, word_addr};
    x = x ^ (x >> 16);
    x = x * 32'h7FEB_352D;
    x = x ^ (x >> 15);
    x = x * 32'h846C_A68B;
    x = x ^ (x >> 16);
    memory_hash = x[13:0];
  endfunction

  function automatic logic [31:0] backing_read(input logic [29:0] word_addr);
    integer start_idx, slot_idx;
    backing_read = memory_pattern(word_addr);
    start_idx = memory_hash(word_addr);
    for (int k = 0; k < MEM_SLOTS; k++) begin
      slot_idx = (start_idx + k) & (MEM_SLOTS - 1);
      if (!mem_slot_valid[slot_idx]) break;
      if (mem_slot_addr[slot_idx] == word_addr) begin
        backing_read = mem_slot_data[slot_idx];
        break;
      end
    end
  endfunction

  function automatic logic [31:0] reference_mem_read(input logic [29:0] word_addr);
    integer start_idx, slot_idx;
    reference_mem_read = memory_pattern(word_addr);
    start_idx = memory_hash(word_addr);
    for (int k = 0; k < MEM_SLOTS; k++) begin
      slot_idx = (start_idx + k) & (MEM_SLOTS - 1);
      if (!ref_slot_valid[slot_idx]) break;
      if (ref_slot_addr[slot_idx] == word_addr) begin
        reference_mem_read = ref_slot_data[slot_idx];
        break;
      end
    end
  endfunction

  task automatic backing_write(input logic [29:0] word_addr, input logic [31:0] write_data);
    integer start_idx, slot_idx; logic found;
    start_idx = memory_hash(word_addr); found = 1'b0;
    for (int k = 0; k < MEM_SLOTS; k++) begin
      slot_idx = (start_idx + k) & (MEM_SLOTS - 1);
      if (mem_slot_valid[slot_idx] && mem_slot_addr[slot_idx] == word_addr) begin
        mem_slot_data[slot_idx] = write_data; found = 1'b1; break;
      end
      if (!mem_slot_valid[slot_idx]) begin
        mem_slot_valid[slot_idx] = 1'b1;
        mem_slot_addr[slot_idx]  = word_addr;
        mem_slot_data[slot_idx]  = write_data; found = 1'b1; break;
      end
    end
    if (!found) $fatal(1, "Backing-memory sparse table is full");
  endtask

  task automatic reference_mem_write(input logic [29:0] word_addr, input logic [31:0] write_data);
    integer start_idx, slot_idx; logic found;
    start_idx = memory_hash(word_addr); found = 1'b0;
    for (int k = 0; k < MEM_SLOTS; k++) begin
      slot_idx = (start_idx + k) & (MEM_SLOTS - 1);
      if (ref_slot_valid[slot_idx] && ref_slot_addr[slot_idx] == word_addr) begin
        ref_slot_data[slot_idx] = write_data; found = 1'b1; break;
      end
      if (!ref_slot_valid[slot_idx]) begin
        ref_slot_valid[slot_idx] = 1'b1;
        ref_slot_addr[slot_idx]  = word_addr;
        ref_slot_data[slot_idx]  = write_data; found = 1'b1; break;
      end
    end
    if (!found) $fatal(1, "Reference-memory sparse table is full");
  endtask

  // --------------------------------------------------------------------------
  // Memory response timing models and stall tracking
  // --------------------------------------------------------------------------
  logic [1:0] mem_mode = 2'd0;
  logic [1:0] wait_cnt = 2'd0;
  logic [15:0] lfsr = 16'hACE1;
  logic mem_init = 1'b0;
  integer unsigned cycle_count = 0;

  // FSM transition and stall tracking
  logic [1:0]  st_prev = 2'd0;
  int unsigned cov_tr     [10];     // FSM transitions
  int unsigned cov_stall  [3];      // memory stalls: FILL, WRITE_READ, WRITE_MEM

  // Stall tracking for long/b2b coverage
  logic [1:0] stall_state_prev = 2'd0;
  logic       stall_prev = 1'b0;
  int unsigned stall_consec [4]; // indexed by dut_state value
  int unsigned cov_stall_long [3]; // long stall (>1 cycle) per state: FILL,WREAD,WMEM
  int unsigned cov_stall_b2b  [3]; // back-to-back stalls per state: FILL,WREAD,WMEM

  // Combinational read data for the currently presented word address.
  // It is recomputed whenever mem_req_addr or any backing-memory location
  // changes.  The cache only samples mem_resp_rdata when mem_resp_ready is
  // high, at which point the presented address is stable (see
  // a_memory_request_stable), so stale backing-memory data is never returned
  // after the backing memory is updated -- without any mem_rev hack.
  always_comb begin
    mem_resp_rdata = backing_read(mem_req_addr[31:2]);
  end

  always_comb begin
    case (mem_mode)
      2'd0: mem_resp_ready = 1'b1;
      2'd1: mem_resp_ready = (wait_cnt == 2'd0);
      default: mem_resp_ready = lfsr[0];
    endcase
  end

  /* verilator lint_off BLKSEQ */
  always @(posedge clk) begin
    int stall_idx;
    cycle_count <= cycle_count + 1;
    wait_cnt    <= wait_cnt + 2'd1;
    lfsr        <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
    if (mem_init) begin
      for (int i = 0; i < MEM_SLOTS; i++) mem_slot_valid[i] = 1'b0;

    end else if (mem_req_valid && mem_req_we && mem_resp_ready) begin
      backing_write(mem_req_addr[31:2], mem_req_wdata);

    end
    // FSM transition and stall counting (st_prev tracks previous state)
    stall_state_prev <= dut_state;
    stall_prev       <= (!mem_resp_ready && mem_req_valid);
    if (rst_n) begin
      case ({st_prev, dut_state})
        {S_IDLE,  S_IDLE }: cov_tr[0] <= cov_tr[0] + 1;
        {S_IDLE,  S_FILL }: cov_tr[1] <= cov_tr[1] + 1;
        {S_IDLE,  S_WREAD}: cov_tr[2] <= cov_tr[2] + 1;
        {S_IDLE,  S_WMEM }: cov_tr[3] <= cov_tr[3] + 1;
        {S_FILL,  S_FILL }: cov_tr[4] <= cov_tr[4] + 1;
        {S_FILL,  S_IDLE }: cov_tr[5] <= cov_tr[5] + 1;
        {S_WREAD, S_WREAD}: cov_tr[6] <= cov_tr[6] + 1;
        {S_WREAD, S_WMEM }: cov_tr[7] <= cov_tr[7] + 1;
        {S_WMEM,  S_WMEM }: cov_tr[8] <= cov_tr[8] + 1;
        {S_WMEM,  S_IDLE }: cov_tr[9] <= cov_tr[9] + 1;
        default: ;
      endcase
      if (dut_state == S_FILL  && !mem_resp_ready) cov_stall[0] <= cov_stall[0] + 1;
      if (dut_state == S_WREAD && !mem_resp_ready) cov_stall[1] <= cov_stall[1] + 1;
      if (dut_state == S_WMEM  && !mem_resp_ready) cov_stall[2] <= cov_stall[2] + 1;
    end
    st_prev <= dut_state;

    // Stall tracking for long/b2b coverage (states FILL=1, WREAD=2, WMEM=3 map to idx 0,1,2)
    stall_idx = dut_state - 1; // FILL->0, WREAD->1, WMEM->2
    if (!mem_resp_ready && mem_req_valid && (dut_state != S_IDLE)) begin
      if (dut_state == stall_state_prev)
        stall_consec[dut_state] <= stall_consec[dut_state] + 1;
      else
        stall_consec[dut_state] <= 1;
    end else begin
      stall_consec[dut_state] <= 0;
    end
    if (!mem_resp_ready && mem_req_valid && (dut_state != S_IDLE)) begin
      if (stall_consec[dut_state] > 1)
        cov_stall_long[stall_idx] <= cov_stall_long[stall_idx] + 1;
      if (stall_prev && (dut_state == stall_state_prev))
        cov_stall_b2b[stall_idx] <= cov_stall_b2b[stall_idx] + 1;
    end
  end
  /* verilator lint_on BLKSEQ */

  // --------------------------------------------------------------------------
  // Assertions
  // --------------------------------------------------------------------------
`define CACHE_SVA_CLK @(posedge clk) disable iff (!rst_n)

  a_cpu_request_stable: assert property (`CACHE_SVA_CLK
    (req_valid && !resp_ready) |=>
      (req_valid && $stable({req_we, req_addr, req_wdata, req_size})))
    else $fatal(1, "CPU request changed before resp_ready");

  a_memory_request_stable: assert property (`CACHE_SVA_CLK
    (mem_req_valid && !mem_resp_ready) |=>
      (mem_req_valid && $stable({mem_req_we, mem_req_addr, mem_req_wdata})))
    else $fatal(1, "Memory request changed while stalled");

  a_idle_has_no_memory_request: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE) |-> !mem_req_valid)
    else $fatal(1, "Memory request in IDLE");

  a_refill_is_read: assert property (`CACHE_SVA_CLK
    (dut_state == S_FILL) |->
      (mem_req_valid && !mem_req_we &&
       mem_req_addr == (dut.lat_line_base + (32'(dut.fill_word) << 2))))
    else $fatal(1, "Wrong fill address");

  a_memory_write_only_in_write_mem: assert property (`CACHE_SVA_CLK
    (mem_req_valid && mem_req_we) |-> (dut_state == S_WMEM))
    else $fatal(1, "Memory write outside WRITE_MEM");

  a_idle_read_hit_response: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid && !req_we && dut.hit) |-> resp_ready)
    else $fatal(1, "Read hit not accepted in IDLE");

  a_reset_state: assert property (@(posedge clk)
    !rst_n |-> (dut_state == S_IDLE && dut.rd_hit_count == 32'd0 && dut.rd_miss_count == 32'd0 &&
                dut.wr_hit_count == 32'd0 && dut.wr_miss_count == 32'd0))
    else $fatal(1, "Reset did not clear FSM/counters");

  a_idle_resp: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid) |-> (resp_ready == (!req_we && dut.hit)))
    else $fatal(1, "In IDLE only a read hit may complete");

  a_idle_noreq_ready: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && !req_valid) |-> resp_ready)
    else $fatal(1, "Idle cache must be ready");

  a_fill_resp: assert property (`CACHE_SVA_CLK
    (dut_state == S_FILL) |-> (resp_ready == (mem_resp_ready && dut.last_beat)))
    else $fatal(1, "resp_ready only on the last fill beat");

  a_wread_noresp: assert property (`CACHE_SVA_CLK
    (dut_state == S_WREAD) |-> !resp_ready)
    else $fatal(1, "resp_ready during WRITE_READ");

  a_wread_req: assert property (`CACHE_SVA_CLK
    (dut_state == S_WREAD) |->
      (mem_req_valid && !mem_req_we && mem_req_addr == {req_addr[31:2], 2'b00}))
    else $fatal(1, "Wrong WRITE_READ request");

  a_wmem_req: assert property (`CACHE_SVA_CLK
    (dut_state == S_WMEM) |->
      (mem_req_valid && mem_req_we && mem_req_addr == {req_addr[31:2], 2'b00} &&
       resp_ready == mem_resp_ready))
    else $fatal(1, "Wrong WRITE_MEM request/handshake");

  a_wmem_word_data: assert property (`CACHE_SVA_CLK
    (dut_state == S_WMEM && req_size[1]) |-> (mem_req_wdata == req_wdata))
    else $fatal(1, "Word store must write req_wdata unchanged");

  a_idle_next: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid) |=>
      (dut_state == ((!$past(req_we)) ? ($past(dut.hit) ? S_IDLE : S_FILL) :
                     ($past(req_size[1]) ? S_WMEM : S_WREAD))))
    else $fatal(1, "Wrong IDLE next state");

  a_fill_progress: assert property (`CACHE_SVA_CLK
    (dut_state == S_FILL && mem_resp_ready && !dut.last_beat) |=>
      (dut_state == S_FILL && dut.fill_word == $past(dut.fill_word) + 2'd1))
    else $fatal(1, "fill_word did not advance");

  a_fill_exit: assert property (`CACHE_SVA_CLK
    (dut_state == S_FILL && mem_resp_ready && dut.last_beat) |=> (dut_state == S_IDLE))
    else $fatal(1, "Last fill beat must return to IDLE");

  a_fill_stall: assert property (`CACHE_SVA_CLK
    (dut_state == S_FILL && !mem_resp_ready) |=> (dut_state == S_FILL && $stable(dut.fill_word)))
    else $fatal(1, "FSM moved while memory not ready (fill)");

  a_wread_next: assert property (`CACHE_SVA_CLK
    (dut_state == S_WREAD) |=> (dut_state == ($past(mem_resp_ready) ? S_WMEM : S_WREAD)))
    else $fatal(1, "WRITE_READ next state wrong");

  a_wmem_next: assert property (`CACHE_SVA_CLK
    (dut_state == S_WMEM) |=> (dut_state == ($past(mem_resp_ready) ? S_IDLE : S_WMEM)))
    else $fatal(1, "WRITE_MEM next state wrong");

  a_cnt_once: assert property (`CACHE_SVA_CLK
    $onehot0({dut.rd_hit_count  != $past(dut.rd_hit_count),  dut.rd_miss_count != $past(dut.rd_miss_count),
              dut.wr_hit_count  != $past(dut.wr_hit_count),  dut.wr_miss_count != $past(dut.wr_miss_count)}))
    else $fatal(1, "More than one counter changed in one cycle");

  a_cnt_cause: assert property (`CACHE_SVA_CLK
    ((dut.rd_hit_count  != $past(dut.rd_hit_count))  || (dut.rd_miss_count != $past(dut.rd_miss_count)) ||
     (dut.wr_hit_count  != $past(dut.wr_hit_count))  || (dut.wr_miss_count != $past(dut.wr_miss_count))) |->
      ($past(dut_state) == S_IDLE && $past(req_valid)))
    else $fatal(1, "Counter changed without an accepted request in IDLE");

  a_cnt_rd_hit: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid && !req_we && dut.hit) |=>
      (dut.rd_hit_count == $past(dut.rd_hit_count) + 32'd1))
    else $fatal(1, "Read hit not counted once");

  a_cnt_rd_miss: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid && !req_we && !dut.hit) |=>
      (dut.rd_miss_count == $past(dut.rd_miss_count) + 32'd1))
    else $fatal(1, "Read miss not counted once");

  a_cnt_wr_hit: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid && req_we && dut.hit) |=>
      (dut.wr_hit_count == $past(dut.wr_hit_count) + 32'd1))
    else $fatal(1, "Write hit not counted once");

  a_cnt_wr_miss: assert property (`CACHE_SVA_CLK
    (dut_state == S_IDLE && req_valid && req_we && !dut.hit) |=>
      (dut.wr_miss_count == $past(dut.wr_miss_count) + 32'd1))
    else $fatal(1, "Write miss not counted once");

  for (genvar g = 0; g < NUM_SETS; g++) begin : g_line
    a_line_stable: assert property (`CACHE_SVA_CLK
      (!((dut_state == S_IDLE && req_valid && !req_we && !dut.hit && req_addr[7:4] == 4'(g)) ||
         (dut_state == S_FILL && mem_resp_ready && dut.last_beat && req_addr[7:4] == 4'(g))))
        |=> ($stable(dut.valid_array[g]) && $stable(dut.tag_array[g])))
      else $fatal(1, "tag/valid changed outside a refill (write miss allocated?)");
    a_fill_validates: assert property (`CACHE_SVA_CLK
      (dut_state == S_FILL && mem_resp_ready && dut.last_beat && req_addr[7:4] == 4'(g))
        |=> (dut.valid_array[g] && dut.tag_array[g] == $past(req_addr[31:8])))
      else $fatal(1, "Line not validated with the right tag");
  end

`undef CACHE_SVA_CLK

  // --------------------------------------------------------------------------
  // Cover properties (Verilator --assert compatible)
  // --------------------------------------------------------------------------
  // FSM state coverage
  c_fsm_idle:   cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_IDLE));
  c_fsm_fill:   cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_FILL));
  c_fsm_wread:  cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_WREAD));
  c_fsm_wmem:   cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_WMEM));

  // FSM transition coverage
  c_tr_idle_idle:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_IDLE  && dut_state == S_IDLE ));
  c_tr_idle_fill:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_IDLE  && dut_state == S_FILL ));
  c_tr_idle_wread: cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_IDLE  && dut_state == S_WREAD ));
  c_tr_idle_wmem:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_IDLE  && dut_state == S_WMEM ));
  c_tr_fill_fill:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_FILL && dut_state == S_FILL ));
  c_tr_fill_idle:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_FILL && dut_state == S_IDLE ));
  c_tr_wread_wread:cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_WREAD&& dut_state == S_WREAD ));
  c_tr_wread_wmem: cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_WREAD&& dut_state == S_WMEM ));
  c_tr_wmem_wmem:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_WMEM && dut_state == S_WMEM ));
  c_tr_wmem_idle:  cover property (@(posedge clk) disable iff (!rst_n) ($past(dut_state) == S_WMEM && dut_state == S_IDLE ));

  // Stall coverage per state
  c_stall_fill: cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_FILL  && !mem_resp_ready));
  c_stall_wread:cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_WREAD && !mem_resp_ready));
  c_stall_wmem: cover property (@(posedge clk) disable iff (!rst_n) (dut_state == S_WMEM  && !mem_resp_ready));

  // --------------------------------------------------------------------------
  // Reference cache model
  // --------------------------------------------------------------------------
  logic        ref_valid [NUM_SETS];
  logic [23:0] ref_tag   [NUM_SETS];
  logic [31:0] ref_data  [NUM_SETS][WORDS_PER_LINE];

  logic [31:0] exp_rd_hits   = 32'd0;
  logic [31:0] exp_rd_misses = 32'd0;
  logic [31:0] exp_wr_hits   = 32'd0;
  logic [31:0] exp_wr_misses = 32'd0;

  longint unsigned total_accesses       = 0;
  longint unsigned total_latency_cycles = 0;
  longint unsigned total_stall_cycles   = 0;
  int unsigned     max_latency_cycles   = 0;

  // Functional coverage counters
  int unsigned cov_read_hit      = 0;
  int unsigned cov_read_miss     = 0;
  int unsigned cov_write_hit     = 0;
  int unsigned cov_write_miss    = 0;
  int unsigned cov_byte_store    = 0;
  int unsigned cov_half_store    = 0;
  int unsigned cov_word_store    = 0;
  int unsigned cov_rsvd_store    = 0;   // reserved size 2'b11
  int unsigned cov_conflict_miss = 0;
  int unsigned cov_tag_bit [24];
  int unsigned cov_refill_word [WORDS_PER_LINE];
  int unsigned cov_fill_idx    [NUM_SETS];
  int unsigned cov_wrhit_idx   [NUM_SETS];
  int unsigned cov_rdhit       [NUM_SETS][WORDS_PER_LINE];
  int unsigned cov_byte_offset [4];     // byte offset 0..3
  int unsigned cov_crit_word   [WORDS_PER_LINE]; // critical word first in miss
  int unsigned cov_reset_state [4];     // reset in IDLE/FILL/WREAD/WMEM

  // Cross coverage (counter based: Verilator 5.020 has no covergroup support)
  int unsigned cov_sz_op  [4][2];   // size {B,H,W,R} x {read,write}
  int unsigned cov_op_hit [2][2];   // {read,write} x {miss,hit}
  // --------------------------------------------------------------------------
  // Random generator
  // --------------------------------------------------------------------------
  logic [31:0] rng = 32'h1;
  function automatic logic [31:0] random32();
    rng = rng ^ (rng << 13);
    rng = rng ^ (rng >> 17);
    rng = rng ^ (rng << 5);
    random32 = rng;
  endfunction

  // --------------------------------------------------------------------------
  // Reset (model reset is a separate task: every DUT reset must be followed by it)
  // --------------------------------------------------------------------------
  task automatic reset_model(input bit clear_memory);
    for (int i = 0; i < NUM_SETS; i++) begin
      ref_valid[i] = 1'b0; ref_tag[i] = '0;
      for (int j = 0; j < WORDS_PER_LINE; j++) ref_data[i][j] = 32'd0;
    end
    if (clear_memory) begin
      for (int i = 0; i < MEM_SLOTS; i++) ref_slot_valid[i] = 1'b0;
    end
    exp_rd_hits = 0; exp_rd_misses = 0; exp_wr_hits = 0; exp_wr_misses = 0;
    total_accesses = 0; total_latency_cycles = 0; total_stall_cycles = 0; max_latency_cycles = 0;
  endtask

  task automatic reset_dut(input bit clear_memory);
    begin
      @(negedge clk);
      rst_n     = 1'b0;
      req_valid = 1'b0; req_we = 1'b0;
      req_addr  = 32'd0; req_wdata = 32'd0; req_size = SZ_W;
      mem_init  = clear_memory;
      @(posedge clk); #1;
      mem_init = 1'b0;
      repeat (2) begin @(posedge clk); #1; end
      @(negedge clk); rst_n = 1'b1;
      reset_model(clear_memory);
      @(posedge clk); #1;
    end
  endtask

  // --------------------------------------------------------------------------
  // Main self-checking transaction
  // --------------------------------------------------------------------------
  task automatic access_cache(
    input bit write_enable, input logic [1:0] access_size,
    input logic [31:0] address, input logic [31:0] write_data, input int idle_after
  );
    logic [3:0]  byte_enable;
    logic [31:0] aligned_write_data, byte_mask, old_word, merged_word;
    logic [31:0] expected_read_data, observed_read_data;
    logic [23:0] address_tag, tag_xor;
    logic [3:0]  set_index;
    logic [1:0]  word_index;
    logic        was_valid, expected_hit;
    int unsigned start_cycle, timeout_count, latency_cycles;
    logic [29:0] word_key;
    logic [31:0] line_base;
    int unsigned size_idx;

    set_index   = address[7:4];
    word_index  = address[3:2];
    address_tag = address[31:8];
    word_key    = address[31:2];

    was_valid = ref_valid[set_index];
    expected_hit = ref_valid[set_index] && (ref_tag[set_index] == address_tag);
    tag_xor = ref_tag[set_index] ^ address_tag;
    expected_read_data = expected_hit ? ref_data[set_index][word_index] : reference_mem_read(word_key);

    case (access_size)
      SZ_B: begin
        byte_enable = 4'b0001 << address[1:0];
        aligned_write_data = {4{write_data[7:0]}};
        size_idx = 0;
      end
      SZ_H: begin
        byte_enable = address[1] ? 4'b1100 : 4'b0011;
        aligned_write_data = {2{write_data[15:0]}};
        size_idx = 1;
      end
      SZ_R: begin // reserved size: treated as word access
        byte_enable = 4'b1111;
        aligned_write_data = write_data;
        size_idx = 3;
      end
      default: begin // SZ_W
        byte_enable = 4'b1111;
        aligned_write_data = write_data;
        size_idx = 2;
      end
    endcase

    byte_mask = {{8{byte_enable[3]}},{8{byte_enable[2]}},{8{byte_enable[1]}},{8{byte_enable[0]}}};
    old_word = reference_mem_read(word_key);
    merged_word = (old_word & ~byte_mask) | (aligned_write_data & byte_mask);

    req_valid = 1'b1; req_we = write_enable; req_addr = address;
    req_wdata = write_data; req_size = access_size;
    start_cycle = cycle_count; timeout_count = 0;
    #1;

    while (resp_ready !== 1'b1) begin
      @(negedge clk);
      timeout_count++;
      if (timeout_count > MAX_WAIT)
        $fatal(1, "TIMEOUT addr=0x%08h we=%0b size=%0d state=%0d", address, write_enable, access_size, dut_state);
    end

    observed_read_data = resp_rdata;
    @(posedge clk); #1;
    latency_cycles = cycle_count - start_cycle;
    req_valid = 1'b0; req_we = 1'b0;

    if (!write_enable && observed_read_data !== expected_read_data) begin
      $display("FAIL READ addr=0x%08h got=0x%08h exp=0x%08h hit=%0b", address, observed_read_data, expected_read_data, expected_hit);
      $fatal(1, "Read data mismatch");
    end

    if (write_enable) begin
      if (expected_hit) begin
        exp_wr_hits++; cov_write_hit++;
        ref_data[set_index][word_index] = merged_word;
      end else begin
        exp_wr_misses++; cov_write_miss++;
      end
      reference_mem_write(word_key, merged_word);
      case (access_size)
        SZ_B: begin cov_byte_store++; cov_byte_offset[address[1:0]]++; end
        SZ_H: begin cov_half_store++; cov_byte_offset[address[1] ? 2 : 0]++; end
        SZ_R: begin cov_rsvd_store++; cov_byte_offset[address[1:0]]++; end
        default: begin cov_word_store++; cov_byte_offset[address[1:0]]++; end
      endcase
    end else if (expected_hit) begin
      exp_rd_hits++; cov_read_hit++;
      cov_rdhit[set_index][word_index]++;
      cov_byte_offset[address[1:0]]++;
    end else begin
      exp_rd_misses++; cov_read_miss++;
      if (was_valid) cov_conflict_miss++;
      cov_crit_word[word_index]++;   // critical word: first word requested in this miss
      cov_byte_offset[address[1:0]]++;
      line_base = {address[31:4], 4'b0000};
      for (int j = 0; j < WORDS_PER_LINE; j++)
        ref_data[set_index][j] = reference_mem_read((line_base >> 2) + 30'(j));
      ref_tag[set_index] = address_tag;
      ref_valid[set_index] = 1'b1;
      cov_refill_word[word_index]++;
      if (was_valid) begin
        for (int b = 0; b < 24; b++)
          if (tag_xor == (24'd1 << b)) cov_tag_bit[b]++;
      end
    end

    if (dut.rd_hit_count !== exp_rd_hits || dut.rd_miss_count !== exp_rd_misses ||
        dut.wr_hit_count !== exp_wr_hits || dut.wr_miss_count !== exp_wr_misses ||
        dut.hit_count !== (exp_rd_hits + exp_wr_hits) ||
        dut.miss_count !== (exp_rd_misses + exp_wr_misses)) begin
      $display("COUNTER MISMATCH: dut rd h/m=%0d/%0d wr h/m=%0d/%0d | exp rd h/m=%0d/%0d wr h/m=%0d/%0d",
        dut.rd_hit_count, dut.rd_miss_count, dut.wr_hit_count, dut.wr_miss_count,
        exp_rd_hits, exp_rd_misses, exp_wr_hits, exp_wr_misses);
      $fatal(1, "Performance counter mismatch");
    end

    if (backing_read(word_key) !== reference_mem_read(word_key))
      $fatal(1, "Backing memory mismatch at word address 0x%08h", {word_key,2'b00});

    total_accesses++;
    total_latency_cycles += latency_cycles;
    if (latency_cycles > 1) total_stall_cycles += (latency_cycles - 1);
    if (latency_cycles > max_latency_cycles) max_latency_cycles = latency_cycles;

    cov_sz_op[size_idx][write_enable ? 1 : 0]++;
    cov_op_hit[write_enable ? 1 : 0][expected_hit ? 1 : 0]++;

    if (!write_enable && !expected_hit) cov_fill_idx[set_index]++;
    if (write_enable && expected_hit) cov_wrhit_idx[set_index]++;

    if ($test$plusargs("verbose")) begin
      $display("%s%s addr=0x%08h %s data=0x%08h latency=%0d",
        write_enable ? "WR":"RD",
        (access_size==SZ_B)?".B":(access_size==SZ_H)?".H":(access_size==SZ_R)?".R":".W",
        address, expected_hit?"HIT":"MISS",
        write_enable?write_data:observed_read_data, latency_cycles);
    end

    if (idle_after > 0) begin
      repeat (idle_after) begin @(posedge clk); #1; end
    end
  endtask

  task automatic rd(input logic [31:0] a, input int idle=0); access_cache(1'b0, SZ_W, a, 32'd0, idle); endtask
  task automatic rd_size(input logic [31:0] a, input logic [1:0] s, input int idle=0); access_cache(1'b0, s, a, 32'd0, idle); endtask
  task automatic wr(input logic [31:0] a, input logic [31:0] d, input int idle=0); access_cache(1'b1, SZ_W, a, d, idle); endtask
  task automatic wr_size(input logic [31:0] a, input logic [1:0] s, input logic [31:0] d, input int idle=0); access_cache(1'b1, s, a, d, idle); endtask

  // Clear both sparse memory models (used after manual memory writes in reset tests)
  task automatic clear_all_memory;
    for (int i = 0; i < MEM_SLOTS; i++) begin
      mem_slot_valid[i] = 1'b0; mem_slot_addr[i]  = '0; mem_slot_data[i]  = '0;
      ref_slot_valid[i] = 1'b0; ref_slot_addr[i]  = '0; ref_slot_data[i]  = '0;
    end
  endtask

  // --------------------------------------------------------------------------
  // Memory consistency scan
  // --------------------------------------------------------------------------
  task automatic check_full_memory;
    logic [31:0] actual, expected;
    for (int i = 0; i < MEM_SLOTS; i++) begin
      if (mem_slot_valid[i]) begin
        actual = backing_read(mem_slot_addr[i]);
        expected = reference_mem_read(mem_slot_addr[i]);
        if (actual !== expected) $fatal(1, "MEM MISMATCH word 0x%08h", {mem_slot_addr[i],2'b00});
      end
    end
    for (int i = 0; i < MEM_SLOTS; i++) begin
      if (ref_slot_valid[i]) begin
        actual = backing_read(ref_slot_addr[i]);
        expected = reference_mem_read(ref_slot_addr[i]);
        if (actual !== expected) $fatal(1, "REF MEM MISMATCH word 0x%08h", {ref_slot_addr[i],2'b00});
      end
    end
    $display("PASS: sparse backing memory matches reference");
  endtask

  // --------------------------------------------------------------------------
  // Hit rate & CPI report
  // --------------------------------------------------------------------------
  task automatic report_performance(input string label);
    real hit_rate, avg_latency;
    longint unsigned hits, misses;
    hits   = longint'(exp_rd_hits) + longint'(exp_wr_hits);
    misses = longint'(exp_rd_misses) + longint'(exp_wr_misses);
    hit_rate  = (total_accesses != 0) ? 100.0 * hits / total_accesses : 0.0;
    avg_latency = (total_accesses != 0) ? 1.0 * total_latency_cycles / total_accesses : 0.0;
    $display("\n================ %s ================", label);
    $display("RD hit/miss : %0d / %0d", exp_rd_hits, exp_rd_misses);
    $display("WR hit/miss : %0d / %0d", exp_wr_hits, exp_wr_misses);
    $display("Total hits  : %0d", hits);
    $display("Total misses: %0d", misses);
    $display("Total accesses: %0d", total_accesses);
    $display("Hit rate    : %0.2f %%", hit_rate);
    $display("Avg latency : %0.2f cycles/access", avg_latency);
    $display("Stall cycles: %0d", total_stall_cycles);
    $display("Max latency : %0d cycles", max_latency_cycles);
    if (misses + hits != total_accesses) $fatal(1, "hits+misses != accesses");
    $display("=====================================\n");
  endtask

  // --------------------------------------------------------------------------
  // Directed tests
  // --------------------------------------------------------------------------
  task automatic directed_tests;
    $display("\n[TEST] Directed read/write/conflict");
    rd(32'h0000_0000, 0); rd(32'h0000_0000, 0);
    rd(32'h0000_0004, 0); rd(32'h0000_0008, 0); rd(32'h0000_000C, 0);
    wr(32'h0000_0004, 32'hDEAD_BEEF, 0);
    rd(32'h0000_0004, 0);
    rd(32'h0000_0100, 0);
    rd(32'h0000_0000, 0);
    rd(32'h0000_0000, 0);
    wr(32'h0000_0200, 32'h1234_5678, 0);
    rd(32'h0000_0000, 0);
    rd(32'h0000_0200, 0);
    rd(32'h0000_0040, 0);
    wr_size(32'h0000_0041, SZ_B, 32'h0000_005A, 0);
    rd(32'h0000_0040, 0);
    wr_size(32'h0000_0042, SZ_H, 32'h0000_BEEF, 0);
    rd(32'h0000_0040, 0);
    wr_size(32'h0000_0040, SZ_B, 32'h0000_00A5, 0);
    rd(32'h0000_0040, 0);
    wr_size(32'h0000_0040, SZ_H, 32'h0000_1357, 0);
    rd(32'h0000_0040, 0);
    wr_size(32'h0000_0502, SZ_B, 32'h0000_0077, 0);
    rd(32'h0000_0500, 0);
    wr_size(32'h0000_0A06, SZ_H, 32'h0000_CAFE, 0);
    rd(32'h0000_0A04, 0);
    $display("PASS directed");
  endtask

  // --------------------------------------------------------------------------
  // Corner cases
  // --------------------------------------------------------------------------
  task automatic reset_during_every_state_test;
    logic [31:0] a;
    int          guard, beat;
    logic [1:0]  suite_mode;
    int          stall_cycles;
    $display("\n[TEST] Reset during every FSM state");
    suite_mode = mem_mode; // remember suite's mode, restore at end

    // ---- Reset in IDLE (no outstanding request) ----
    mem_mode = 2'd1; // slow memory for deterministic state control
    a = 32'h0000_0A00;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset in IDLE: FSM not in IDLE (state=%0d)", dut_state);
    cov_reset_state[0]++; // reset in IDLE
    rst_n = 1'b0; req_valid = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset in IDLE: FSM not back to IDLE after rst_n=0");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    @(posedge clk); #1;

    // ---- Reset during MISS_FILL, every beat ----
    for (beat = 0; beat < WORDS_PER_LINE; beat++) begin
      a = 32'h0000_0B00 + (32'(beat) * 4);
      req_valid = 1'b1; req_we = 1'b0; req_addr = a; req_wdata = 0; req_size = SZ_W;
      guard = 0;
      @(negedge clk);
      while (dut_state != S_FILL && guard < 100) begin @(negedge clk); guard++; end
      if (dut_state != S_FILL) $fatal(1, "Reset during fill beat %0d: never entered FILL", beat);
      // Wait until we're on the specific beat
      while (dut.fill_word != beat[1:0] && guard < 200) begin @(negedge clk); guard++; end
      if (dut.fill_word != beat[1:0]) $fatal(1, "Reset during fill beat %0d: wrong fill_word=%0d", beat, dut.fill_word);
      if (dut_state != S_FILL) $fatal(1, "Reset during fill beat %0d: not in FILL at reset time", beat);
      cov_reset_state[1]++; // reset in FILL
      rst_n = 1'b0; req_valid = 1'b0;
      @(negedge clk);
      if (dut_state != S_IDLE) $fatal(1, "Reset during fill beat %0d: FSM not back to IDLE", beat);
      @(negedge clk);
      rst_n = 1'b1;
      reset_model(1'b0);
      @(posedge clk); #1;
    end

    // ---- Reset during WRITE_READ ----
    mem_mode = 2'd1; // slow memory so WRITE_READ stalls
    a = 32'h0000_0C01; // byte address -> partial store -> WRITE_READ
    req_valid = 1'b1; req_we = 1'b1; req_addr = a; req_wdata = 32'hAAAA_5555; req_size = SZ_B;
    guard = 0;
    @(negedge clk);
    while (dut_state != S_WREAD && guard < 100) begin @(negedge clk); guard++; end
    if (dut_state != S_WREAD) $fatal(1, "Reset during WRITE_READ: never entered WREAD (state=%0d)", dut_state);
    cov_reset_state[2]++; // reset in WREAD
    rst_n = 1'b0; req_valid = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset during WRITE_READ: FSM not back to IDLE");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    @(posedge clk); #1;

    // ---- Reset during WRITE_MEM ----
    mem_mode = 2'd1; // slow memory so WRITE_MEM stalls
    a = 32'h0000_0D00; // word address -> WRITE_MEM
    req_valid = 1'b1; req_we = 1'b1; req_addr = a; req_wdata = 32'h1234_5678; req_size = SZ_W;
    guard = 0;
    @(negedge clk);
    while (dut_state != S_WMEM && guard < 100) begin @(negedge clk); guard++; end
    if (dut_state != S_WMEM) $fatal(1, "Reset during WRITE_MEM: never entered WMEM (state=%0d)", dut_state);
    cov_reset_state[3]++; // reset in WMEM
    rst_n = 1'b0; req_valid = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset during WRITE_MEM: FSM not back to IDLE");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    @(posedge clk); #1;

    // ---- Reset during a stall (mode 1: wait_cnt != 0) ----
    mem_mode = 2'd1; // deterministic stalls
    a = 32'h0000_0E00;
    req_valid = 1'b1; req_we = 1'b0; req_addr = a; req_wdata = 0; req_size = SZ_W;
    guard = 0;
    @(negedge clk);
    // Wait until we're in FILL with a stall (mem_resp_ready == 0)
    while (!((dut_state == S_FILL) && !mem_resp_ready) && guard < 200) begin @(negedge clk); guard++; end
    if (!((dut_state == S_FILL) && !mem_resp_ready)) $fatal(1, "Reset during stall: never saw stalled FILL (state=%0d ready=%0b)", dut_state, mem_resp_ready);
    if (dut_state != S_FILL) $fatal(1, "Reset during stall: not in FILL at reset time");
    rst_n = 1'b0; req_valid = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset during stall: FSM not back to IDLE");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    @(posedge clk); #1;

    // ---- Reset with req_valid still asserted ----
    mem_mode = 2'd1;
    a = 32'h0000_0F00;
    req_valid = 1'b1; req_we = 1'b0; req_addr = a; req_wdata = 0; req_size = SZ_W;
    guard = 0;
    @(negedge clk);
    while (dut_state != S_FILL && guard < 100) begin @(negedge clk); guard++; end
    if (dut_state != S_FILL) $fatal(1, "Reset with req_valid: never entered FILL");
    rst_n = 1'b0; // req_valid still asserted!
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset with req_valid: FSM not back to IDLE");
    @(negedge clk);
    rst_n = 1'b1;
    req_valid = 1'b0; // deassert after reset
    reset_model(1'b0);
    @(posedge clk); #1;

    // ---- Reset immediately after reset (counters zero, FSM IDLE, caches invalid) ----
    mem_mode = 2'd0;
    rst_n = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Immediate re-reset: FSM not in IDLE");
    if (dut.rd_hit_count != 0 || dut.rd_miss_count != 0 || dut.wr_hit_count != 0 || dut.wr_miss_count != 0)
      $fatal(1, "Immediate re-reset: counters not zero");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    @(posedge clk); #1;

    mem_mode = suite_mode; // restore suite's mode only at end
    clear_all_memory(); // manual memory writes in this test bypass the reference model
    $display("PASS reset during every state");
  endtask

  task automatic reset_during_fill_test;
    logic [31:0] a;
    logic [1:0]  saved_mode;
    int          guard;
    $display("\n[TEST] Reset during MISS_FILL (original)");
    a = 32'h0000_0300;
    saved_mode = mem_mode;
    mem_mode  = 2'd1; // slow memory
    req_valid = 1'b1; req_we = 1'b0; req_addr = a; req_wdata = 0; req_size = SZ_W;
    guard = 0;
    @(negedge clk);
    while (dut_state != S_FILL && guard < 100) begin @(negedge clk); guard++; end
    if (dut_state != S_FILL) $fatal(1, "DUT never entered MISS_FILL");
    @(negedge clk);
    rst_n     = 1'b0; req_valid = 1'b0;
    @(negedge clk);
    if (dut_state != S_IDLE) $fatal(1, "Reset did not return FSM to IDLE");
    @(negedge clk);
    rst_n = 1'b1;
    reset_model(1'b0);
    mem_mode = saved_mode;
    @(posedge clk); #1;
    rd(a, 0); rd(a, 0);
    if (exp_rd_hits != 1 || exp_rd_misses != 1) $fatal(1, "Post-reset counts wrong");
    $display("PASS reset during fill");
  endtask

  task automatic write_miss_then_read_same_address;
    $display("\n[TEST] Write miss then read same address");
    wr(32'h0000_0700, 32'hCAFE_BABE, 0); // miss, no allocate, memory updated
    rd(32'h0000_0700, 0); // miss -> fetches CAFE_BABE from memory
    $display("PASS write-miss-then-read");
  endtask

  task automatic back_to_back_stress_test;
    logic [31:0] a;
    $display("\n[TEST] Back-to-back stress, no idle");
    for (int i = 0; i < 64; i++) begin
      a = 32'h0000_1000 + (32'(i) * 4);
      if (i % 2 == 0) wr(a, 32'h5555_0000 | 32'(i), 0);
      else            rd(a, 0);
    end
    $display("PASS back-to-back stress");
  endtask

  task automatic back_to_back_write_test;
    logic [31:0] base = 32'h0000_2000;
    $display("\n[TEST] Back-to-back write miss then hit sequences");

    // Write miss to fresh line
    wr(base,       32'h1111_1111, 0); // miss
    wr(base + 4,   32'h2222_2222, 0); // hit (same line, different word)
    rd(base,       0);               // hit
    rd(base + 4,   0);               // hit
    wr(base + 8,   32'h3333_3333, 0); // hit
    rd(base + 8,   0);               // hit
    wr(base + 12,  32'h4444_4444, 0); // hit
    rd(base + 12,  0);               // hit

    // Write miss to same set index different tag (conflict eviction)
    wr(base + 32'h1000, 32'h5555_5555, 0); // miss (same set, different tag)
    rd(base, 0);                          // miss (line was evicted)
    rd(base + 32'h1000, 0);               // hit

    // Write miss then immediate read miss to same address (no-allocate)
    wr(base + 32'h2000, 32'h6666_6666, 0); // miss
    rd(base + 32'h2000, 0);                // miss (fills from memory)

    // Back-to-back writes to same word
    wr(base + 16, 32'h7777_7777, 0); // miss
    wr(base + 16, 32'h8888_8888, 0); // hit
    wr(base + 16, 32'h9999_9999, 0); // hit
    rd(base + 16, 0);                // hit

    $display("PASS back-to-back write test");
  endtask

  task automatic out_of_order_word_access_test;
    logic [31:0] base;
    $display("\n[TEST] Out-of-order word access within a line");
    base = 32'h0000_2000;
    rd(base + 12, 0); // word 3 first
    rd(base + 4,  0); // word 1
    rd(base + 8,  0); // word 2
    rd(base + 0,  0); // word 0 last
    rd(base + 0,  0); // hit
    rd(base + 12, 0); // hit (bypass checked earlier)
    $display("PASS out-of-order word access");
  endtask

  task automatic all_tag_bits_set_test;
    logic [31:0] a;
    $display("\n[TEST] All tag bits set (max tag)");
    for (int i = 0; i < NUM_SETS; i++) begin
      a = 32'hFFFF_FFFC - (32'(i) * 16);
      rd(a, 0);
      wr(a, 32'hDEAD_DEAD, 0);
      rd(a, 0);
    end
    $display("PASS max tag test");
  endtask

  task automatic consecutive_same_address_writes;
    $display("\n[TEST] Consecutive writes same address");
    wr(32'h0000_0900, 32'h1111_1111, 0);
    wr(32'h0000_0900, 32'h2222_2222, 0);
    wr(32'h0000_0900, 32'h3333_3333, 0);
    rd(32'h0000_0900, 0);
    $display("PASS consecutive same-address writes");
  endtask

  task automatic sweep_indices_and_words;
    logic [31:0] a;
    for (int i = 0; i < NUM_SETS; i++)
      for (int j = 0; j < WORDS_PER_LINE; j++) begin
        a = 32'h0000_4000 + (32'(i)*16) + (32'(j)*4);
        rd(a, 0);
      end
    for (int i = 0; i < NUM_SETS; i++)
      for (int j = 0; j < WORDS_PER_LINE; j++) begin
        a = 32'h0000_4000 + (32'(i)*16) + (32'(j)*4);
        wr(a, 32'hC0DE_0000 | (32'(i)<<4) | 32'(j), 0);
      end
    for (int i = 0; i < NUM_SETS; i++)
      for (int j = 0; j < WORDS_PER_LINE; j++) begin
        a = 32'h0000_4000 + (32'(i)*16) + (32'(j)*4);
        rd(a, 0);
      end
  endtask

  task automatic sweep_partial_stores;
    logic [31:0] hb = 32'h0000_0080;
    logic [31:0] mb = 32'h0000_1080;
    rd(hb, 0);
    for (int l=0; l<4; l++) begin wr_size(hb+32'(l), SZ_B, 32'h0000_00A0+32'(l), 0); rd(hb, 0); end
    for (int h=0; h<2; h++) begin wr_size(hb+32'(h*2), SZ_H, 32'h0000_B100+32'(h), 0); rd(hb, 0); end
    for (int l=0; l<4; l++) wr_size(mb+32'(l), SZ_B, 32'h0000_00D0+32'(l), 0);
    for (int h=0; h<2; h++) wr_size(mb+32'(h*2), SZ_H, 32'h0000_C200+32'(h), 0);
    rd(mb, 0); rd(hb, 0);
  endtask

  task automatic sweep_all_tag_bits;
    logic [31:0] base = 32'h0000_0440;
    for (int b=0; b<24; b++) begin
      rd(base, 0);
      rd(base ^ (32'd1 << (8+b)), 0);
      rd(base, 0);
    end
  endtask

  task automatic conflict_eviction_test;
    logic [31:0] a, b;
    int          i, bnum;
    $display("\n[TEST] Conflict eviction - all tag bits and data bits");
    reset_dut(1'b0);

    // Two addresses that map to the same set but different tags
    // Set 0: index = bits [7:4] = 0000
    a = 32'h0000_0000; // tag = 0x000
    b = 32'h0001_0000; // tag = 0x001 (same set 0)

    // Ping-pong between them, toggling tag bit 0 repeatedly
    for (i = 0; i < 8; i++) begin
      rd(a, 0);
      rd(b, 0);
    end

    // Now toggle all 24 tag bits: use addresses that differ in each tag bit position
    // Tag is addr[31:8], so bits 8-31
    for (bnum = 0; bnum < 24; bnum++) begin
      a = 32'h0000_0000;
      b = a ^ (32'd1 << (8 + bnum)); // flip tag bit bnum
      rd(a, 0);
      rd(b, 0);
      rd(a, 0); // should miss again (evicted)
    end

    // Toggle data bits: write all 0xFF then all 0x00 to same word
    wr(32'h0000_0000, 32'hFF_FF_FF_FF, 0);
    rd(32'h0000_0000, 0);
    wr(32'h0000_0000, 32'h00_00_00_00, 0);
    rd(32'h0000_0000, 0);
    wr(32'h0000_0000, 32'h5A5A_5A5A, 0);
    rd(32'h0000_0000, 0);
    wr(32'h0000_0000, 32'hA5A5_A5A5, 0);
    rd(32'h0000_0000, 0);

    $display("PASS conflict eviction test");
  endtask

  task automatic boundary_address_test;
    logic [31:0] a;
    $display("\n[TEST] Boundary addresses");
    reset_dut(1'b0);

    // Address 0
    wr(32'h0000_0000, 32'h0000_0001, 0);
    rd(32'h0000_0000, 0);

    // Address 0xFFFFFFFC (last word-aligned address)
    wr(32'hFFFF_FFFC, 32'hFFFF_FFFF, 0);
    rd(32'hFFFF_FFFC, 0);

    // Line wrap-around: last word of a line then first word of next line
    a = 32'h0000_000C; // word 3 of line 0
    wr(a, 32'hAAAA_AAAA, 0);
    rd(a, 0);
    a = 32'h0000_0010; // word 0 of line 1 (same set index 1)
    wr(a, 32'h5555_5555, 0);
    rd(a, 0);

    // All 4 words of a line at the highest set index
    for (int j = 0; j < WORDS_PER_LINE; j++) begin
      a = 32'h0000_F000 + (32'(j) * 4); // set index = 15
      wr(a, 32'hC0FF_EE00 | 32'(j), 0);
      rd(a, 0);
    end

    $display("PASS boundary address test");
  endtask

  task automatic midrun_reset_test;
    logic [31:0] a = 32'h0000_0810;
    wr(a, 32'hFEED_FACE, 0);
    rd(a, 0); rd(a, 0);
    reset_dut(1'b0);
    rd(a, 0);
    if (dut.data_array[a[7:4]][a[3:2]] !== 32'hFEED_FACE)
      $fatal(1, "Mid-run reset did not preserve backing memory");
    rd(a, 0);
    $display("PASS mid-run reset");
  endtask

  task automatic bypass_critical_word_test;
    logic [31:0] base;
    logic [1:0]  suite_mode;
    $display("\n[TEST] Critical word bypass (word 3 first in miss, instant mem)");
    suite_mode = mem_mode;
    mem_mode = 2'd0; // instant memory for deterministic bypass testing
    reset_dut(1'b0);
    base = 32'h0000_0000; // set 0, clean after reset
    // Word 3 first: fill starts at word 0, word 3 is the LAST beat.
    // With instant memory, each beat completes in 1 cycle. On the last beat,
    // the DUT must bypass mem_resp_rdata (not data_array[3] which is stale).
    rd(base + 12, 0); // miss, word 3 first (beat 3 = last -> bypass exercised!)
    rd(base + 12, 0); // hit
    mem_mode = suite_mode;
    $display("PASS critical word bypass test");
  endtask

  task automatic memory_stall_directed_test;
    logic [31:0] a;
    logic [1:0]  suite_mode;
    $display("\n[TEST] Memory stall injection (modes 1 & 2)");
    suite_mode = mem_mode;

    // ---- Mode 1: deterministic wait-cycle stalls during FILL ----
    mem_mode = 2'd1;
    for (int k = 0; k < 8; k++) begin
      a = 32'h0000_3000 + (32'(k) * 16);
      rd(a, 0);     // miss -> FILL with stalls
      rd(a, 0);     // hit
    end

    // ---- Mode 2: random LFSR stalls during FILL and WMEM ----
    mem_mode = 2'd2;
    for (int k = 0; k < 16; k++) begin
      a = 32'h0000_4000 + (32'(k) * 4);
      if (k % 2 == 0) wr(a, 32'hAA00_0000 | 32'(k), 0); // may hit/miss -> WMEM with stalls
      else            rd(a, 0);                          // may hit/miss -> FILL with stalls
    end

    mem_mode = suite_mode;
    $display("PASS memory stall injection");
  endtask

  task automatic alignment_corner_test;
    logic [31:0] base = 32'h0000_1000;
    logic [31:0] a, d;
    int          o;
    $display("\n[TEST] Alignment corner cases");
    reset_dut(1'b0);

    // Word accesses at all 4 word offsets within a line
    for (o = 0; o < WORDS_PER_LINE; o++) begin
      a = base + (32'(o) * 4);
      wr(a, 32'h1000_0000 | (32'(o) << 8), 0);
      rd(a, 0);
    end

    // Byte stores at offsets 0,1,2,3 then full-word read
    for (o = 0; o < 4; o++) begin
      a = base + 32'(o);
      d = 32'h0000_00A0 + 32'(o);
      wr_size(a, SZ_B, d, 0);
      rd(base, 0); // read whole line word 0
    end

    // Halfword stores at offsets 0 and 2
    wr_size(base,      SZ_H, 32'h0000_BEEF, 0);
    wr_size(base + 2,  SZ_H, 32'h0000_CAFE, 0);
    rd(base, 0);
    rd(base + 4, 0);

    // Byte store at offset 3 (highest byte)
    wr_size(base + 3, SZ_B, 32'h0000_00FF, 0);
    rd(base, 0);

    // Halfword store at offset 2 (crosses word boundary within line)
    wr_size(base + 2, SZ_H, 32'h0000_1234, 0);
    rd(base, 0);

    // Word store then byte read of individual bytes
    wr(base + 8, 32'hDE_AD_BE_EF, 0);
    rd_size(base + 8 + 0, SZ_B, 0);
    rd_size(base + 8 + 1, SZ_B, 0);
    rd_size(base + 8 + 2, SZ_B, 0);
    rd_size(base + 8 + 3, SZ_B, 0);

    // Reserved size 2'b11 (treated as word access by RTL default case)
    wr_size(base + 16, SZ_R, 32'hCAFE_BABE, 0);
    rd_size(base + 16, SZ_R, 0);
    wr_size(base + 20, SZ_R, 32'h1234_5678, 0);
    rd_size(base + 20, SZ_R, 0);

    $display("PASS alignment corner cases");
  endtask

  // --------------------------------------------------------------------------
  // Locality + hit rate / CPI
  // --------------------------------------------------------------------------
  task automatic temporal_locality_test;
    logic [31:0] a;
    reset_dut(1'b0);
    for (int p=0; p<8; p++)
      for (int l=0; l<8; l++) begin
        a = 32'h0001_0000 + (32'(l)*16);
        rd(a, 0);
      end
    if (exp_rd_misses != 8 || exp_rd_hits != 56)
      $fatal(1, "Temporal locality failed: hits=%0d misses=%0d", exp_rd_hits, exp_rd_misses);
    report_performance("TEMPORAL LOCALITY");
  endtask

  task automatic spatial_locality_test;
    logic [31:0] base = 32'h0002_0240;
    reset_dut(1'b0);
    for (int j=0; j<WORDS_PER_LINE; j++) rd(base + 32'(j)*4, 0);
    if (exp_rd_misses != 1 || exp_rd_hits != 3)
      $fatal(1, "Spatial locality failed: hits=%0d misses=%0d", exp_rd_hits, exp_rd_misses);
    report_performance("SPATIAL LOCALITY");
  endtask

  task automatic conflict_locality_test;
    logic [31:0] a = 32'h0000_0200, b = 32'h0000_1200;
    reset_dut(1'b0);
    for (int n=0; n<16; n++) begin rd(a,0); rd(b,0); end
    if (exp_rd_hits != 0 || exp_rd_misses != 32)
      $fatal(1, "Conflict locality failed: hits=%0d misses=%0d", exp_rd_hits, exp_rd_misses);
    report_performance("CONFLICT LOCALITY");
  endtask

  // --------------------------------------------------------------------------
  // Random generator for addresses
  // --------------------------------------------------------------------------
  logic [31:0] recent_addr [8];
  logic [2:0] recent_ptr = 3'd0;
  function automatic logic [31:0] generate_address(input logic [31:0] rv);
    logic [31:0] r;
    if (rv[1:0] == 2'b00) begin
      r = recent_addr[rv[4:2]]; r[3:2] = rv[7:6];
    end else begin
      // small hot set of tags + all indices -> many conflicts and hits
      case (rv[14:12])
        3'd0:    r = {16'h8000, 8'd0, rv[27:24], 4'b0000};
        3'd1:    r = {16'hFFFF, 8'd0, rv[27:24], 4'b0000};
        3'd2:    r = {16'h0001, 8'd0, rv[27:24], 4'b0000};
        3'd3:    r = {16'h0000, rv[31:28], rv[23:20], rv[27:24], 4'b0000};
        default: r = {16'h0000, 5'd0, rv[17:15], rv[27:24], 4'b0000};
      endcase
      r[3:2] = rv[9:8];
    end
    generate_address = r;
  endfunction

  task automatic random_test(input int unsigned n);
    logic [31:0] a, rv, wdat;
    int gap;
    for (int k=0; k<n; k++) begin
      rv = random32(); a = generate_address(rv); wdat = random32();
      if (rv[3:2] == 2'b11) gap = int'(rv[5:4]) + 1; else gap = 0;
      if (rv[1:0] == 2'b00) begin
        case (rv[8:7])
          2'b00, 2'b01: wr(a, wdat, gap);
          2'b10: begin a[1:0] = {rv[9],1'b0}; wr_size(a, SZ_H, wdat, gap); end
          default: begin a[1:0] = rv[10:9]; wr_size(a, SZ_B, wdat, gap); end
        endcase
      end else begin
        a[1:0] = rv[11:10];
        rd_size(a, rv[13:12] == 2'b11 ? SZ_W : rv[13:12], gap);
      end
      recent_addr[recent_ptr] = {a[31:2],2'b00}; recent_ptr = recent_ptr + 1;
    end
  endtask

  // --------------------------------------------------------------------------
  // Coverage report
  // --------------------------------------------------------------------------
  task automatic report_coverage;
    int total = 0, covered = 0;
    $display("\n================ FUNCTIONAL COVERAGE ================");
    $display("  [x] read hit            : %0d", cov_read_hit);
    $display("  [x] read miss           : %0d", cov_read_miss);
    $display("  [x] write hit           : %0d", cov_write_hit);
    $display("  [x] write miss          : %0d", cov_write_miss);
    $display("  [x] byte store          : %0d", cov_byte_store);
    $display("  [x] halfword store      : %0d", cov_half_store);
    $display("  [x] word store          : %0d", cov_word_store);
    $display("  [x] reserved store      : %0d", cov_rsvd_store);
    $display("  [x] conflict read miss  : %0d", cov_conflict_miss);

    // Size x type cross coverage (4 sizes x 2 types = 8 bins)
    for (int s = 0; s < 4; s++) begin
      total++; if (cov_sz_op[s][0] > 0) covered++; else $display("  [ ] HOLE: size %0d x read", s);
      total++; if (cov_sz_op[s][1] > 0) covered++; else $display("  [ ] HOLE: size %0d x write", s);
    end

    // Type x hit/miss cross (2 types x 2 hit/miss = 4 bins)
    for (int t = 0; t < 2; t++) begin
      total++; if (cov_op_hit[t][0] > 0) covered++; else $display("  [ ] HOLE: %s x miss", t ? "write" : "read");
      total++; if (cov_op_hit[t][1] > 0) covered++; else $display("  [ ] HOLE: %s x hit", t ? "write" : "read");
    end

    // Tag-bit flip coverage (24 bins)
    for (int i = 0; i < 24; i++) begin
      total++; if (cov_tag_bit[i] > 0) covered++; else $display("  [ ] HOLE: tag-bit %0d flip conflict", i);
    end

    // Fill index coverage (16 bins)
    for (int i = 0; i < NUM_SETS; i++) begin
      total++; if (cov_fill_idx[i] > 0) covered++; else $display("  [ ] HOLE: fill at index %0d", i);
    end

    // Write hit index coverage (16 bins)
    for (int i = 0; i < NUM_SETS; i++) begin
      total++; if (cov_wrhit_idx[i] > 0) covered++; else $display("  [ ] HOLE: write hit at index %0d", i);
    end

    // Read hit per index per word (16 x 4 = 64 bins)
    for (int i = 0; i < NUM_SETS; i++) begin
      for (int j = 0; j < WORDS_PER_LINE; j++) begin
        total++; if (cov_rdhit[i][j] > 0) covered++;
        else $display("  [ ] HOLE: read hit idx=%0d word=%0d", i, j);
      end
    end

    // Refill word coverage (4 bins)
    for (int i = 0; i < WORDS_PER_LINE; i++) begin
      total++; if (cov_refill_word[i] > 0) covered++; else $display("  [ ] HOLE: refill word %0d requested", i);
    end

    // Byte offset coverage (4 bins)
    for (int i = 0; i < 4; i++) begin
      total++; if (cov_byte_offset[i] > 0) covered++; else $display("  [ ] HOLE: byte offset %0d", i);
    end

    // Critical word coverage (4 bins)
    for (int i = 0; i < WORDS_PER_LINE; i++) begin
      total++; if (cov_crit_word[i] > 0) covered++; else $display("  [ ] HOLE: critical word %0d first in miss", i);
    end

    // Reset state coverage (4 bins: IDLE, FILL, WREAD, WMEM)
    for (int i = 0; i < 4; i++) begin
      total++; if (cov_reset_state[i] > 0) covered++; else $display("  [ ] HOLE: reset in state %0d", i);
    end

    // Long stall coverage (3 bins)
    for (int i = 0; i < 3; i++) begin
      total++; if (cov_stall_long[i] > 0) covered++; else $display("  [ ] HOLE: long stall in state %0d", i);
    end

    // Back-to-back stall coverage (3 bins)
    for (int i = 0; i < 3; i++) begin
      total++; if (cov_stall_b2b[i] > 0) covered++; else $display("  [ ] HOLE: back-to-back stall in state %0d", i);
    end

    // FSM transition coverage (10 bins)
    for (int i = 0; i < 10; i++) begin
      total++; if (cov_tr[i] > 0) covered++; else $display("  [ ] HOLE: FSM transition #%0d", i);
    end

    // Stall coverage (3 bins)
    for (int i = 0; i < 3; i++) begin
      total++; if (cov_stall[i] > 0) covered++; else $display("  [ ] HOLE: memory stall in state #%0d", i);
    end

    $display("  Covered: %0d/%0d", covered, total);
    if (covered != total) $fatal(1, "Functional coverage holes");
    $display("=====================================================");
  endtask

  // --------------------------------------------------------------------------
  // Suite runner
  // --------------------------------------------------------------------------
  task automatic run_suite(input logic [1:0] mode, input int unsigned nops);
    mem_mode = mode;
    $display("\n====================================================");
    $display("RUN SUITE: memory mode %0d", mode);
    reset_dut(1'b1);
    directed_tests();
    reset_during_every_state_test();
    reset_during_fill_test();
    alignment_corner_test();
    write_miss_then_read_same_address();
    back_to_back_stress_test();
    back_to_back_write_test();
    out_of_order_word_access_test();
    all_tag_bits_set_test();
    consecutive_same_address_writes();
    sweep_indices_and_words();
    sweep_partial_stores();
    sweep_all_tag_bits();
    conflict_eviction_test();
    boundary_address_test();
    midrun_reset_test();
    bypass_critical_word_test();
    memory_stall_directed_test();
    random_test(nops);
    check_full_memory();
    report_performance("FULL FUNCTIONAL SUITE");
    $display("PASS: memory mode %0d suite completed", mode);
  endtask

  // --------------------------------------------------------------------------
  // Main
  // --------------------------------------------------------------------------
  int unsigned seed, nops;
  initial begin
    if (!$value$plusargs("seed=%d", seed)) seed = 32'd1;
    if (!$value$plusargs("nops=%d", nops)) nops = 3000;
    rng = seed ^ 32'h9E37_79B9; if (rng == 0) rng = 1;
    $display("TB config: seed=%0d nops=%0d", seed, nops);

    for (int i=0; i<MEM_SLOTS; i++) begin mem_slot_valid[i]=0; mem_slot_addr[i]='0; mem_slot_data[i]='0;
      ref_slot_valid[i]=0; ref_slot_addr[i]='0; ref_slot_data[i]='0; end
    for (int i=0; i<NUM_SETS; i++) begin ref_valid[i]=0; ref_tag[i]='0;
      for (int j=0; j<WORDS_PER_LINE; j++) ref_data[i][j]='0; end
    for (int i=0; i<24; i++) cov_tag_bit[i]=0;
    for (int i=0; i<WORDS_PER_LINE; i++) cov_refill_word[i]=0;
    for (int i=0; i<NUM_SETS; i++) begin cov_fill_idx[i]=0; cov_wrhit_idx[i]=0;
      for (int j=0; j<WORDS_PER_LINE; j++) cov_rdhit[i][j]=0; end
    for (int i=0; i<4; i++) cov_byte_offset[i]=0;
    for (int i=0; i<WORDS_PER_LINE; i++) cov_crit_word[i]=0;
    for (int i=0; i<4; i++) cov_reset_state[i]=0;
    for (int i=0; i<3; i++) begin cov_stall[i]=0; cov_stall_long[i]=0; cov_stall_b2b[i]=0; end
    for (int i=0; i<4; i++) stall_consec[i]=0;
    for (int i=0; i<4; i++) for (int w=0; w<2; w++) cov_sz_op[i][w]=0;
    cov_rsvd_store = 0;
    for (int i=0; i<2; i++) for (int h=0; h<2; h++) cov_op_hit[i][h]=0;
    for (int i=0; i<10; i++) cov_tr[i]=0;
    for (int i=0; i<8; i++) recent_addr[i]='0;

    reset_dut(1'b1);
    run_suite(2'd0, nops);
    run_suite(2'd1, nops);
    run_suite(2'd2, nops);

    mem_mode = 2'd0;
    temporal_locality_test();
    spatial_locality_test();
    conflict_locality_test();

    report_coverage();

    $display("\nALL CACHE TESTS PASSED");
    $finish;
  end

  initial begin #500_000_000; $fatal(1, "GLOBAL TIMEOUT"); end

endmodule
