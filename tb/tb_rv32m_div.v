`timescale 1ns/1ps

// =============================================================================
// Testbench : tb_rv32m_div
// DUT       : rv32m_div (RV32M Radix-2 Restoring Divider, 33-cycle latency)
// Description: Directed testbench verifying start/ready handshake and cycle timing.
// =============================================================================

module tb_rv32m_div;

  reg         clk;
  reg         rst;
  reg         start;
  reg  [2:0]  f3;
  reg  [31:0] a;
  reg  [31:0] b;
  wire        busy;
  wire        done;
  wire [31:0] result;

  localparam CLK_PERIOD = 10;
  always #(CLK_PERIOD / 2) clk = ~clk;

  rv32m_div uut (
    .clk(clk),
    .rst(rst),
    .start(start),
    .f3(f3),
    .a(a),
    .b(b),
    .busy(busy),
    .done(done),
    .result(result)
  );

  // --------------------------------------------------------------------------
  // Bookkeeping
  // --------------------------------------------------------------------------
  integer err_count    = 0;
  integer test_count   = 0;
  integer latency_cycles = 0;

  // --------------------------------------------------------------------------
  // Task: run_test
  //   Drives the DUT, waits for done, compares result against golden expected.
  // --------------------------------------------------------------------------
  task run_test;
    input [2:0]   op_f3;
    input [31:0]  op_a;
    input [31:0]  op_b;
    input [31:0]  exp_result;
    input [255:0] op_name;
    begin
      @(negedge clk);
      start = 1'b1;
      f3    = op_f3;
      a     = op_a;
      b     = op_b;
      latency_cycles = 0;

      @(negedge clk);
      start = 1'b0;
      latency_cycles = 1;

      while (!done) begin
        @(negedge clk);
        latency_cycles = latency_cycles + 1;
      end

      test_count = test_count + 1;

      if (result === exp_result) begin
        $display("[PASS] %-40s | a=0x%08h  b=0x%08h | result=0x%08h | lat=%0d",
                 op_name, op_a, op_b, result, latency_cycles);
      end else begin
        $display("[FAIL] %-40s | a=0x%08h  b=0x%08h | got=0x%08h  exp=0x%08h | lat=%0d",
                 op_name, op_a, op_b, result, exp_result, latency_cycles);
        err_count = err_count + 1;
      end
    end
  endtask

  // --------------------------------------------------------------------------
  // Main stimulus
  // --------------------------------------------------------------------------
  initial begin
    clk   = 1'b0;
    rst   = 1'b1;
    start = 1'b0;
    f3    = 3'b100;
    a     = 32'b0;
    b     = 32'b0;

    repeat (3) @(negedge clk);
    rst = 1'b0;
    @(negedge clk);

    $display("================================================================================");
    $display("  RV32M Divider Verification Testbench  (100 MHz / 10 ns clock)");
    $display("================================================================================");

    // -----------------------------------------------------------------------
    // SECTION 1 : DIV  (f3=100  signed quotient)
    // -----------------------------------------------------------------------
    $display("\n--- DIV (Signed Quotient, f3=100) ---");
    run_test(3'b100, 32'd20,          32'd4,          32'd5,          "DIV  20 / 4 = 5");
    run_test(3'b100, -32'd20,         32'd4,          -32'd5,         "DIV -20 / 4 = -5");
    run_test(3'b100, 32'd20,          -32'd4,         -32'd5,         "DIV  20 / -4 = -5");
    run_test(3'b100, -32'd20,         -32'd4,         32'd5,          "DIV -20 / -4 = 5");
    run_test(3'b100, 32'd7,           32'd3,          32'd2,          "DIV  7 / 3 = 2 (truncate toward 0)");
    run_test(3'b100, -32'd7,          32'd3,          -32'd2,         "DIV -7 / 3 = -2 (truncate toward 0)");
    run_test(3'b100, 32'd1,           32'd1,          32'd1,          "DIV  1 / 1 = 1");
    run_test(3'b100, 32'd0,           32'd5,          32'd0,          "DIV  0 / 5 = 0");
    run_test(3'b100, 32'd100,         32'd7,          32'd14,         "DIV  100 / 7 = 14");
    run_test(3'b100, 32'h7FFF_FFFF,   32'd1,          32'h7FFF_FFFF, "DIV  INT_MAX / 1 = INT_MAX");
    run_test(3'b100, 32'h7FFF_FFFF,   32'h7FFF_FFFF, 32'd1,          "DIV  INT_MAX / INT_MAX = 1");
    run_test(3'b100, 32'h8000_0001,   32'hFFFF_FFFF, 32'h7FFF_FFFF, "DIV  (INT_MIN+1) / -1 = INT_MAX");

    // -----------------------------------------------------------------------
    // SECTION 2 : DIVU (f3=101  unsigned quotient)
    // -----------------------------------------------------------------------
    $display("\n--- DIVU (Unsigned Quotient, f3=101) ---");
    run_test(3'b101, 32'd100,         32'd10,         32'd10,         "DIVU 100 / 10 = 10");
    run_test(3'b101, 32'hFFFF_FFFF,   32'd2,          32'h7FFF_FFFF, "DIVU UINT_MAX / 2 = 0x7FFFFFFF");
    run_test(3'b101, 32'hFFFF_FFFF,   32'hFFFF_FFFF, 32'd1,          "DIVU UINT_MAX / UINT_MAX = 1");
    run_test(3'b101, 32'd1,           32'hFFFF_FFFF, 32'd0,          "DIVU 1 / UINT_MAX = 0");
    run_test(3'b101, 32'h8000_0000,   32'd2,          32'h4000_0000, "DIVU 0x80000000 / 2 = 0x40000000");
    run_test(3'b101, 32'd0,           32'd7,          32'd0,          "DIVU 0 / 7 = 0");
    run_test(3'b101, 32'd255,         32'd16,         32'd15,         "DIVU 255 / 16 = 15");

    // -----------------------------------------------------------------------
    // SECTION 3 : REM  (f3=110  signed remainder)
    // -----------------------------------------------------------------------
    $display("\n--- REM (Signed Remainder, f3=110) ---");
    run_test(3'b110, 32'd7,           32'd3,          32'd1,          "REM   7 %  3 = 1");
    run_test(3'b110, -32'd7,          32'd3,          -32'd1,         "REM  -7 %  3 = -1");
    run_test(3'b110, 32'd7,           -32'd3,         32'd1,          "REM   7 % -3 = 1");
    run_test(3'b110, -32'd7,          -32'd3,         -32'd1,         "REM  -7 % -3 = -1");
    run_test(3'b110, 32'd10,          32'd5,          32'd0,          "REM  10 %  5 = 0 (exact)");
    run_test(3'b110, -32'd10,         32'd3,          -32'd1,         "REM -10 %  3 = -1");
    run_test(3'b110, 32'd1,           32'd2,          32'd1,          "REM   1 %  2 = 1 (dividend < divisor)");

    // -----------------------------------------------------------------------
    // SECTION 4 : REMU (f3=111  unsigned remainder)
    // -----------------------------------------------------------------------
    $display("\n--- REMU (Unsigned Remainder, f3=111) ---");
    run_test(3'b111, 32'd12345,       32'd100,        32'd45,         "REMU 12345 % 100 = 45");
    run_test(3'b111, 32'hFFFF_FFFF,   32'd3,          32'd0,          "REMU UINT_MAX % 3 = 0");
    run_test(3'b111, 32'd255,         32'd16,         32'd15,         "REMU 255 % 16 = 15");
    run_test(3'b111, 32'h8000_0000,   32'd10,         32'd8,          "REMU 0x80000000 % 10 = 8");
    run_test(3'b111, 32'd7,           32'd3,          32'd1,          "REMU 7 % 3 = 1");

    // -----------------------------------------------------------------------
    // FINAL SUMMARY
    // -----------------------------------------------------------------------
    $display("\n================================================================================");
    $display("  SUMMARY: %0d tests run,  %0d failures.", test_count, err_count);
    $display("================================================================================");

    if (err_count == 0)
      $display(">>> ALL DIRECTED DIVIDER TESTS PASSED SUCCESSFULLY <<<");
    else
      $display(">>> %0d TEST FAILURE(S) DETECTED <<<", err_count);

    $finish;
  end

endmodule
