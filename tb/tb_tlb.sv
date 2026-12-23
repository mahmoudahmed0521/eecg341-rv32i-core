// Standalone test of tlb.sv + ptw.sv with a model page table (writes tlb_unit.vcd).
`timescale 1ns/1ps
module tb_tlb;
  logic clk = 1'b0, rst_n = 1'b0;
  always #5 clk <= ~clk;

  logic        valid = 0, is_store = 0;
  logic [31:0] vaddr = 0;
  logic        hit, perm_r, perm_w, idle, fault, req, refill_en, refill_r, refill_w;
  logic [31:0] paddr, req_addr, rdata;
  logic [23:0] refill_vpn, refill_ppn;
  logic [31:0] pt [0:63];

  assign rdata = pt[6'((req_addr - 32'h3F00) >> 2)];

  tlb tlb_i (.clk, .rst_n, .lookup_valid(valid), .vaddr, .tlb_hit(hit), .paddr,
             .perm_r, .perm_w, .refill_en, .refill_vpn, .refill_ppn, .refill_r, .refill_w);
  ptw ptw_i (.clk, .rst_n, .start(valid && !hit && idle), .is_store, .vaddr, .idle, .fault,
             .mem_req_valid(req), .mem_req_addr(req_addr), .mem_resp_ready(req),
             .mem_resp_rdata(rdata), .refill_en, .refill_vpn, .refill_ppn, .refill_r, .refill_w);

  int checks = 0, errors = 0;
  task automatic check(input bit ok, input string what);
    checks++;
    if (!ok) begin errors++; $display("FAIL: %s", what); end
  endtask

  task automatic access(input logic [31:0] va, input bit st,
                        output bit walked, output bit faulted, output logic [31:0] pa);
    @(negedge clk);
    vaddr = va; is_store = st; valid = 1;
    walked = 0;
    #1;
    while (!hit && !fault) begin walked = 1; @(negedge clk); #1; end
    faulted = fault || (st ? !perm_w : !perm_r);
    pa = paddr;
    @(negedge clk);
    valid = 0;
  endtask

  bit w, f;
  logic [31:0] pa;

  initial begin
    $dumpfile("tlb_unit.vcd");
    $dumpvars(0, tb_tlb);
    for (int i = 0; i < 64; i++) pt[i] = (32'(63 - i) << 8) | 32'h7;
    pt[20] = 32'h6;                    // V=0 although R and W are set
    pt[21] = (32'd21 << 8) | 32'h3;    // read-only
    repeat (2) @(negedge clk);
    rst_n = 1;

    access(32'h0000_0134, 0, w, f, pa);
    check(w && !f && pa == 32'h0000_3E34, "first access misses and translates");
    access(32'h0000_01FC, 1, w, f, pa);
    check(!w && !f && pa == 32'h0000_3EFC, "same page hits");

    for (int p = 2; p <= 8; p++) access(32'(p) << 8, 0, w, f, pa);
    for (int p = 1; p <= 8; p++) begin
      access(32'(p) << 8, 0, w, f, pa);
      check(!w && !f && pa == (32'(63 - p) << 8), "8 pages all resident");
    end

    access(32'h0000_0900, 0, w, f, pa);
    check(w && !f, "9th page misses");
    access(32'h0000_0200, 0, w, f, pa);
    check(!w, "page 2 still resident");
    access(32'h0000_0100, 0, w, f, pa);
    check(w, "FIFO evicted page 1 (oldest)");

    access(32'h0000_1400, 0, w, f, pa);
    check(w && f, "invalid PTE faults");
    access(32'h0000_1400, 0, w, f, pa);
    check(w && f, "invalid PTE was not cached");

    access(32'h0000_1500, 1, w, f, pa);
    check(w && f, "store to read-only page faults on walk");
    access(32'h0000_1500, 0, w, f, pa);
    check(w && !f, "load from read-only page is allowed");
    access(32'h0000_1500, 1, w, f, pa);
    check(!w && f, "store to read-only page faults on TLB hit");

    access(32'h0000_4000, 0, w, f, pa);
    check(w && f, "VPN outside the table faults");

    $display("tb_tlb: %0d checks, %0d errors", checks, errors);
    if (errors != 0) $fatal(1, "tb_tlb failed");
    $finish;
  end
endmodule : tb_tlb
