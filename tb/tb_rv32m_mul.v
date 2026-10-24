`timescale 1ns/1ps

module tb_rv32m_mul;

  reg         clk;
  reg         start;
  reg  [2:0]  f3;
  reg  [31:0] a;
  reg  [31:0] b;
  wire        done;
  wire [31:0] result;

  // 100 MHz clock generation (Period = 10 ns)
  localparam CLK_PERIOD = 10;
  always #(CLK_PERIOD / 2) clk = ~clk;

  // Instantiate multiplier Unit Under Test
  rv32m_mul uut (
    .clk(clk),
    .start(start),
    .f3(f3),
    .a(a),
    .b(b),
    .done(done),
    .result(result)
  );

  integer err_count = 0;
  integer test_count = 0;
  integer latency_cycles = 0;
  integer stream_i;
  integer random_i;
  integer random_seed;
  localparam integer STREAM_LEN = 60;
  localparam integer RANDOM_TEST_COUNT = 75;

  // Synchronous test task: drives on negedge to provide clean setup/hold margin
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
        $display("[PASS] %-28s | a=0x%08h b=0x%08h | result=0x%08h | latency=%0d cycles (%0d ns)",
                 op_name, op_a, op_b, result, latency_cycles, latency_cycles * CLK_PERIOD);
      end else begin
        $display("[FAIL] %-28s | a=0x%08h b=0x%08h | got=0x%08h exp=0x%08h | latency=%0d cycles",
                 op_name, op_a, op_b, result, exp_result, latency_cycles);
        err_count = err_count + 1;
      end
    end
  endtask


  // Reference model for the four RV32M multiplication operations.
  // MUL returns the low word; MULH/MULHSU/MULHU return the high word.
  function [31:0] reference_result;
    input [2:0]  op_f3;
    input [31:0] op_a;
    input [31:0] op_b;
    reg signed [63:0] signed_a;
    reg signed [63:0] signed_b;
    reg signed [63:0] signed_product;
    reg        [63:0] unsigned_product;
    begin
      case (op_f3)
        3'b000: begin
          unsigned_product = {32'b0, op_a} * {32'b0, op_b};
          reference_result = unsigned_product[31:0];
        end
        3'b001: begin
          signed_a = $signed({{32{op_a[31]}}, op_a});
          signed_b = $signed({{32{op_b[31]}}, op_b});
          signed_product = signed_a * signed_b;
          reference_result = signed_product[63:32];
        end
        3'b010: begin
          signed_a = $signed({{32{op_a[31]}}, op_a});
          signed_b = $signed({32'b0, op_b});
          signed_product = signed_a * signed_b;
          reference_result = signed_product[63:32];
        end
        3'b011: begin
          unsigned_product = {32'b0, op_a} * {32'b0, op_b};
          reference_result = unsigned_product[63:32];
        end
        default: reference_result = 32'hxxxxxxxx;
      endcase
    end
  endfunction

  // Seeded randomized testing. The operation rotates through MUL, MULH,
  // MULHSU and MULHU so every operation is exercised by randomized operands.
  task run_random_test;
    input integer random_index;
    reg [2:0]  random_f3;
    reg [31:0] random_a;
    reg [31:0] random_b;
    reg [31:0] expected_random_result;
    begin
      random_a = $random(random_seed);
      random_b = $random(random_seed);
      random_f3 = random_index % 4;
      expected_random_result = reference_result(random_f3, random_a, random_b);
      run_test(random_f3, random_a, random_b, expected_random_result,
               "Randomized arithmetic");
    end
  endtask

  // Check one result from the back-to-back stream. Stream operands are
  // a=(index+1), b=(index+2), using MUL (low 32 bits).
  task check_stream_result;
    input integer result_index;
    reg [31:0] expected_stream_result;
    begin
      expected_stream_result = (result_index + 1) * (result_index + 2);
      test_count = test_count + 1;
      if ((done === 1'b1) && (result === expected_stream_result)) begin
        $display("[PASS] Stream output %0d | result=%0d (0x%08h) | done=%0b",
                 result_index, result, result, done);
      end else begin
        $display("[FAIL] Stream output %0d | got=0x%08h done=%0b | expected=0x%08h",
                 result_index, result, done, expected_stream_result);
        err_count = err_count + 1;
      end
    end
  endtask

  initial begin
    clk   = 1'b0;
    start = 1'b0;
    f3    = 3'b000;
    a     = 32'b0;
    b     = 32'b0;
    random_seed = 32'h13579BDF;

    // NORMAL MODE FIRST: isolated requests, waiting for each result.
    // This produces the conventional low-utilization waveform in the first half.
    repeat (3) @(negedge clk);

    $display("================================================================================");
    $display("  RV32M Multiplier Verification (100 MHz clock, 10 ns period)");
    $display("  First: directed and randomized operations | Second: sustained pipelined stream");
    $display("================================================================================");
    $display("--------------------------------------------------------------------------------");
    $display("  PHASE 1: Normal single-operation tests");
    $display("--------------------------------------------------------------------------------");

    // 1. MUL (f3 = 3'b000, lower 32 bits of product)
    run_test(3'b000, 32'd6, 32'd7, 32'd42, "MUL (6 * 7)");
    run_test(3'b000, -32'd10, 32'd5, -32'd50, "MUL (-10 * 5)");
    run_test(3'b000, -32'd25, -32'd4, 32'd100, "MUL (-25 * -4)");
    run_test(3'b000, 32'h00010000, 32'h00020000, 32'h00000000, "MUL (low 32b truncate)");
    run_test(3'b000, 32'h12345678, 32'h00000002, 32'h2468ACF0, "MUL (large values)");

    // 2. MULH (f3 = 3'b001, signed * signed upper 32 bits)
    run_test(3'b001, 32'h7FFFFFFF, 32'h7FFFFFFF, 32'h3FFFFFFF, "MULH (MAX_INT * MAX_INT)");
    run_test(3'b001, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'h00000000, "MULH (-1 * -1 = +1)");
    run_test(3'b001, -32'd2, 32'd10, 32'hFFFFFFFF, "MULH (-2 * 10 = -20 upper)");
    run_test(3'b001, 32'h00010000, 32'h00020000, 32'h00000002, "MULH (positive upper)");
    run_test(3'b001, 32'h80000000, 32'h80000000, 32'h40000000, "MULH (MIN_INT * MIN_INT)");

    // 3. MULHSU (f3 = 3'b010, signed * unsigned upper 32 bits)
    run_test(3'b010, -32'd1, 32'd1, 32'hFFFFFFFF, "MULHSU (-1 * 1 unsigned)");
    run_test(3'b010, -32'd1, 32'hFFFFFFFF, 32'hFFFFFFFF, "MULHSU (-1 * MAX_UINT)");
    run_test(3'b010, 32'd100, 32'd200, 32'h00000000, "MULHSU (+100 * +200)");
    run_test(3'b010, -32'd65536, 32'd131072, 32'hFFFFFFFE, "MULHSU (negative upper)");

    // 4. MULHU (f3 = 3'b011, unsigned * unsigned upper 32 bits)
    run_test(3'b011, 32'hFFFFFFFF, 32'hFFFFFFFF, 32'hFFFFFFFE, "MULHU (MAX_UINT * MAX_UINT)");
    run_test(3'b011, 32'h80000000, 32'h80000000, 32'h40000000, "MULHU (2^31 * 2^31)");
    run_test(3'b011, 32'd1000, 32'd2000, 32'h00000000, "MULHU (small unsigned)");
    run_test(3'b011, 32'h00010000, 32'h00020000, 32'h00000002, "MULHU (upper product)");


    // RANDOMIZED MODE: exercise all four operations with 75 seeded operand pairs.
    $display("--------------------------------------------------------------------------------");
    $display("  RANDOMIZED ARITHMETIC TESTS (%0d cases)", RANDOM_TEST_COUNT);
    $display("--------------------------------------------------------------------------------");

    for (random_i = 0; random_i < RANDOM_TEST_COUNT; random_i = random_i + 1) begin
      run_random_test(random_i);
    end

    // PIPELINED MODE SECOND: keep start asserted and provide one new request
    // every clock cycle for 60 cycles. This makes the second half of the
    // waveform visibly dense, with result/done updating on consecutive cycles.
    $display("--------------------------------------------------------------------------------");
    $display("  PHASE 2: Sustained pipeline throughput (%0d requests)", STREAM_LEN);
    $display("--------------------------------------------------------------------------------");

    for (stream_i = 0; stream_i < STREAM_LEN; stream_i = stream_i + 1) begin
      @(negedge clk);
      start = 1'b1;
      f3    = 3'b000;                 // MUL: return lower 32 product bits
      a     = stream_i + 1;
      b     = stream_i + 2;

      // The output from request (stream_i - 3) is now visible. The first
      // three input cycles fill the pipeline before a result is checked.
      if (stream_i >= 3)
        check_stream_result(stream_i - 3);
    end

    // Stop issuing requests, then check the final three results as the
    // pipeline drains. All outputs should remain one cycle apart.
    @(negedge clk);
    start = 1'b0;
    check_stream_result(STREAM_LEN - 3);

    @(negedge clk);
    check_stream_result(STREAM_LEN - 2);

    @(negedge clk);
    check_stream_result(STREAM_LEN - 1);

    @(negedge clk);
    if (done !== 1'b0) begin
      $display("[FAIL] Pipeline drain | done remained high after final result");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Pipeline drain | done deasserted after final result");
    end

    $display("================================================================================");
    $display("  SUMMARY: %0d tests run, %0d failures.", test_count, err_count);
    $display("  Single-operation Latency : see individual test timings (100 MHz)");
    $display("  Pipeline Throughput      : 1 result / clock cycle in Phase 2 (100 M ops/sec peak)");
    $display("================================================================================");

    if (err_count == 0) $display(">>> ALL TESTS PASSED SUCCESSFULLY <<<");
    else                $display(">>> TEST FAILURES DETECTED <<<");

    $finish;
  end

  always @(posedge clk) begin
    if (mul_start) begin
      repeat (3) @(posedge clk);
      if (!mul_done) begin
        $display("[ASSERTION FAILED] mul_done not asserted exactly 3 cycles after mul_start!");
        $stop;
      end
    end
  end

endmodule
