// ============================================================
// tb_branch_predictor.sv - standalone unit test for the 2-bit BHT + BTB
// Run with:  make bp_test        (writes bp_unit.vcd for GTKWave)
// ============================================================
`timescale 1ns/1ps

module tb_branch_predictor;

  logic        clk   = 1'b0;
  logic        rst_n = 1'b0;
  logic [31:0] fetch_pc      = 32'd0;
  logic        pred_taken;
  logic [31:0] pred_target;
  logic        update_en     = 1'b0;
  logic [31:0] update_pc     = 32'd0;
  logic        update_taken  = 1'b0;
  logic [31:0] update_target = 32'd0;

  branch_predictor #(.ENTRIES(64)) dut (.*);

  always #5 clk <= ~clk;

  int checks = 0;
  int errors = 0;

  // Drive one training update (applied on the clock edge between the two negedges)
  task automatic train(input logic [31:0] pc, input logic taken, input logic [31:0] tgt);
    @(negedge clk);
    update_en = 1'b1; update_pc = pc; update_taken = taken; update_target = tgt;
    @(negedge clk);
    update_en = 1'b0;
  endtask

  // Same signals but with update_en LOW: the predictor must ignore it
  task automatic train_disabled(input logic [31:0] pc, input logic taken, input logic [31:0] tgt);
    @(negedge clk);
    update_en = 1'b0; update_pc = pc; update_taken = taken; update_target = tgt;
    @(negedge clk);
  endtask

  // Look up a PC and compare with the expected prediction
  task automatic expect_pred(input string name, input logic [31:0] pc,
                             input logic exp_taken, input logic [31:0] exp_target);
    fetch_pc = pc;
    #1;
    checks++;
    if (pred_taken !== exp_taken || pred_target !== exp_target) begin
      errors++;
      $error("FAIL %s: pc=%08h got taken=%0b target=%08h, expected taken=%0b target=%08h",
             name, pc, pred_taken, pred_target, exp_taken, exp_target);
    end else begin
      $display("  ok  %-52s taken=%0b target=%08h", name, pred_taken, pred_target);
    end
  endtask

  localparam logic [31:0] A = 32'h0000_0020;   // a branch
  localparam logic [31:0] B = 32'h0000_0120;   // aliases with A (same index, different tag)
  localparam logic [31:0] C = 32'h0000_0060;
  localparam logic [31:0] D = 32'h0000_0080;
  localparam logic [31:0] E = 32'h0000_00A4;

  initial begin
    $dumpfile("bp_unit.vcd");
    $dumpvars(0, tb_branch_predictor);

    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    @(negedge clk);

    $display("1) After reset every branch is predicted NOT taken (target = PC+4)");
    expect_pred("cold branch A", A, 1'b0, A + 32'd4);

    $display("2) One taken update: counter 01 -> 10 and the BTB learns the target");
    train(A, 1'b1, 32'h0000_0008);
    expect_pred("A after 1 taken (weakly taken)", A, 1'b1, 32'h0000_0008);

    $display("3) Hysteresis: a strongly-taken branch needs TWO not-taken to flip");
    train(A, 1'b1, 32'h0000_0008);                       // 10 -> 11
    train(A, 1'b0, 32'h0000_0008);                       // 11 -> 10
    expect_pred("A after 1 not-taken (still taken)", A, 1'b1, 32'h0000_0008);
    train(A, 1'b0, 32'h0000_0008);                       // 10 -> 01
    expect_pred("A after 2 not-taken (now not taken)", A, 1'b0, A + 32'd4);

    $display("4) Saturation at the bottom: needs TWO taken to flip back");
    train(A, 1'b0, 32'h0000_0008);                       // 01 -> 00
    train(A, 1'b0, 32'h0000_0008);                       // stays 00
    train(A, 1'b1, 32'h0000_0008);                       // 00 -> 01
    expect_pred("A after 1 taken from 00 (still not taken)", A, 1'b0, A + 32'd4);
    train(A, 1'b1, 32'h0000_0008);                       // 01 -> 10
    expect_pred("A after 2 taken from 00 (taken)", A, 1'b1, 32'h0000_0008);

    $display("5) Aliasing: B shares A's table index but has a different tag");
    expect_pred("B is not fooled by A's entry (tag mismatch)", B, 1'b0, B + 32'd4);
    train(B, 1'b1, 32'h0000_0040);
    expect_pred("B takes over the entry", B, 1'b1, 32'h0000_0040);
    expect_pred("A was evicted by B", A, 1'b0, A + 32'd4);

    $display("6) A not-taken update never allocates a BTB entry");
    train(C, 1'b0, 32'h0000_0000);
    expect_pred("C after a not-taken update", C, 1'b0, C + 32'd4);

    $display("7) update_en = 0 is ignored");
    train_disabled(C, 1'b1, 32'h0000_0010);
    train_disabled(C, 1'b1, 32'h0000_0010);
    expect_pred("C after disabled updates", C, 1'b0, C + 32'd4);

    $display("8) A new target for the same branch replaces the old one");
    train(D, 1'b1, 32'h0000_0010);
    train(D, 1'b1, 32'h0000_0018);
    expect_pred("D uses the newest target", D, 1'b1, 32'h0000_0018);

    $display("9) Different table indices are independent");
    expect_pred("E (untrained) is not taken while D is trained", E, 1'b0, E + 32'd4);

    $display("10) Reset clears the tables");
    @(negedge clk);
    rst_n = 1'b0;
    #1;
    rst_n = 1'b1;
    @(negedge clk);
    expect_pred("D after reset", D, 1'b0, D + 32'd4);

    if (errors == 0) $display("tb_branch_predictor: PASS (%0d checks)", checks);
    else             $fatal(1, "tb_branch_predictor: FAIL (%0d of %0d checks failed)", errors, checks);
    $finish;
  end

endmodule : tb_branch_predictor
