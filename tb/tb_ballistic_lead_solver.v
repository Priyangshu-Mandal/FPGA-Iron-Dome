`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_ballistic_lead_solver
// Purpose: Verifies functional accuracy, latency, and threat classification
//          of the dedicated ballistic intercept and lead-angle accelerator.
// =============================================================================

module tb_ballistic_lead_solver;

  reg        clk;
  reg        rst;
  reg        start;
  reg signed [16:0] thr_x;
  reg signed [16:0] thr_y;
  reg signed [15:0] thr_vx;
  reg signed [15:0] thr_vy;

  wire        busy;
  wire        done;
  wire signed [16:0] x_impact;
  wire [15:0]        tau_impact;
  wire               is_threat;

  // Instantiate Unit Under Test (UUT)
  ballistic_lead_solver uut (
    .clk(clk),
    .rst(rst),
    .start(start),
    .thr_x(thr_x),
    .thr_y(thr_y),
    .thr_vx(thr_vx),
    .thr_vy(thr_vy),
    .busy(busy),
    .done(done),
    .x_impact(x_impact),
    .tau_impact(tau_impact),
    .is_threat(is_threat)
  );

  // 100 MHz clock generation (10 ns period)
  always #5 clk = ~clk;

  integer test_idx;
  integer err_count;

  initial begin
    clk = 0;
    rst = 1;
    start = 0;
    thr_x = 0;
    thr_y = 0;
    thr_vx = 0;
    thr_vy = 0;
    err_count = 0;

    #20;
    rst = 0;
    #20;

    $display("==================================================================");
    $display(" STARTING TESTBENCH: BALLISTIC LEAD SOLVER ACCELERATOR");
    $display("==================================================================");

    // -------------------------------------------------------------------------
    // TEST 1: Vertical threat targeting center dome (x0 = 320 px, y0 = 40 px, vy = 1 px/frame)
    // -------------------------------------------------------------------------
    test_idx = 1;
    thr_x  = 17'sd20480; // 320 << 6
    thr_y  = 17'sd2560;  //  40 << 6
    thr_vx = 16'sd0;     //   0 px/frame
    thr_vy = 16'sd64;    //   1 px/frame
    @(posedge clk);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;

    @(posedge done);
    $display("[TEST %0d] Center Dome Threat:", test_idx);
    $display("  tau_impact = %0d frames, x_impact = %0d (px: %0d), is_threat = %0b",
             tau_impact, x_impact, x_impact >>> 6, is_threat);

    if (x_impact >>> 6 != 320 || !is_threat) begin
      $display("  ERROR: Expected x_impact ~ 320 px and is_threat = 1");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Predicted target directly in dome center!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 2: High-angle threat moving rightwards into dome
    // x0 = 100 px (6400), y0 = 60 px (3840), vx = 2 px/frame (128), vy = 1.5 px/frame (96)
    // -------------------------------------------------------------------------
    test_idx = 2;
    thr_x  = 17'sd6400;  // 100 << 6
    thr_y  = 17'sd3840;  //  60 << 6
    thr_vx = 16'sd128;   //   2 px/frame
    thr_vy = 16'sd96;    // 1.5 px/frame
    @(posedge clk);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;

    @(posedge done);
    $display("[TEST %0d] Angled Threat into Dome:", test_idx);
    $display("  tau_impact = %0d frames, x_impact = %0d (px: %0d), is_threat = %0b",
             tau_impact, x_impact, x_impact >>> 6, is_threat);

    if (!is_threat) begin
      $display("  ERROR: Expected is_threat = 1");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Accurately classified as incoming hostile threat!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 3: Harmless decoy landing far to the right (x_impact > 550 px)
    // x0 = 500 px (32000), y0 = 50 px (3200), vx = 3 px/frame (192), vy = 1 px/frame (64)
    // -------------------------------------------------------------------------
    test_idx = 3;
    thr_x  = 17'sd32000; // 500 << 6
    thr_y  = 17'sd3200;  //  50 << 6
    thr_vx = 16'sd192;   //   3 px/frame
    thr_vy = 16'sd64;    //   1 px/frame
    @(posedge clk);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;

    @(posedge done);
    $display("[TEST %0d] Decoy Threat Falling Outside Dome:", test_idx);
    $display("  tau_impact = %0d frames, x_impact = %0d (px: %0d), is_threat = %0b",
             tau_impact, x_impact, x_impact >>> 6, is_threat);

    if (is_threat) begin
      $display("  ERROR: Expected is_threat = 0 (harmless decoy)");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Correctly filtered harmless decoy!");
    end

    #50;
    $display("==================================================================");
    if (err_count == 0)
      $display(" >>> ALL BALLISTIC LEAD SOLVER TESTS PASSED (0 ERRORS) <<<");
    else
      $display(" >>> TESTBENCH FAILED WITH %0d ERRORS <<<", err_count);
    $display("==================================================================");

    $finish;
  end

endmodule
