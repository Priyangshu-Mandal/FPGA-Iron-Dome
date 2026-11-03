`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_cordic_engine
// Purpose: Verifies CORDIC vectoring, Euclidean distance calculation, elevation
//          angle, and launch velocity component calculation with clamping.
// =============================================================================

module tb_cordic_engine;

  reg        clk;
  reg        rst;
  reg        start;
  reg signed [16:0] target_x;
  reg signed [16:0] target_y;
  reg signed [16:0] turret_x;
  reg signed [16:0] turret_y;
  reg [15:0]        tau;
  reg signed [15:0] thr_vx;
  reg signed [15:0] thr_vy;

  wire        busy;
  wire        done;
  wire signed [15:0] cmd_vx;
  wire signed [15:0] cmd_vy;
  wire [16:0]        distance;
  wire [15:0]        angle;

  // Instantiate UUT
  cordic_engine uut (
    .clk(clk),
    .rst(rst),
    .start(start),
    .target_x(target_x),
    .target_y(target_y),
    .turret_x(turret_x),
    .turret_y(turret_y),
    .tau(tau),
    .thr_vx(thr_vx),
    .thr_vy(thr_vy),
    .busy(busy),
    .done(done),
    .cmd_vx(cmd_vx),
    .cmd_vy(cmd_vy),
    .distance(distance),
    .angle(angle)
  );

  always #5 clk = ~clk;

  integer err_count;

  initial begin
    clk = 0;
    rst = 1;
    start = 0;
    target_x = 0;
    target_y = 0;
    turret_x = 0;
    turret_y = 0;
    tau = 16'd40;
    thr_vx = 0;
    thr_vy = 0;
    err_count = 0;

    #20;
    rst = 0;
    #20;

    $display("==================================================================");
    $display(" STARTING TESTBENCH: CORDIC & VECTOR NORMALIZATION ACCELERATOR");
    $display("==================================================================");

    // -------------------------------------------------------------------------
    // TEST 1: Equal displacement dX = 100 px, dY = 100 px (45-degree angle)
    // Turret at (200, 400), Target at (300, 300) -> dX = 100 px, dY = -100 px
    // Expected angle: ~45 degrees (8192 in 16-bit format).
    // Expected distance: sqrt(100^2 + 100^2) ~= 141 pixels.
    // -------------------------------------------------------------------------
    turret_x = 17'sd12800; // 200 << 6
    turret_y = 17'sd25600; // 400 << 6
    target_x = 17'sd19200; // 300 << 6
    target_y = 17'sd19200; // 300 << 6
    tau      = 16'd50;
    thr_vx   = 16'sd0;
    thr_vy   = 16'sd0;

    @(posedge clk);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;

    @(posedge done);
    $display("[TEST 1] 45-degree Intercept Geometry:");
    $display("  Distance = %0d px (expected ~141 px)", distance);
    $display("  Angle    = %0d (expected ~8192 for 45 deg)", angle);
    $display("  cmd_vx   = %0d (px/frame: %0d), cmd_vy = %0d (px/frame: %0d)",
             cmd_vx, cmd_vy >>> 6, cmd_vy, cmd_vy >>> 6);

    if (distance < 138 || distance > 144) begin
      $display("  ERROR: Distance out of expected range!");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] CORDIC computed accurate Euclidean distance!");
    end

    if (angle < 8100 || angle > 8300) begin
      $display("  ERROR: Angle out of expected range!");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] CORDIC converged to 45.0 degrees elevation!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 2: High velocity clamping check (dX = 500 px, tau = 10 frames -> vx would be 50 px/frame)
    // Hardware MAX_VX = 384 (6 px/frame). Must be clamped to 384!
    // -------------------------------------------------------------------------
    turret_x = 17'sd6400;  // 100 << 6
    turret_y = 17'sd25600; // 400 << 6
    target_x = 17'sd38400; // 600 << 6 (dX = 500 px = 32000 in Q10.6)
    target_y = 17'sd12800; // 200 << 6
    tau      = 16'd10;     // 10 frames
    thr_vx   = 16'sd0;
    thr_vy   = 16'sd0;

    @(posedge clk);
    start <= 1'b1;
    @(posedge clk);
    start <= 1'b0;

    @(posedge done);
    $display("[TEST 2] Velocity Clamp Test:");
    $display("  cmd_vx = %0d (clamped to +384)", cmd_vx);

    if (cmd_vx != 16'sd384) begin
      $display("  ERROR: cmd_vx not clamped to +384!");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Hardware velocity clamp successfully enforced (+-6 px/frame)!");
    end

    #50;
    $display("==================================================================");
    if (err_count == 0)
      $display(" >>> ALL CORDIC ENGINE TESTS PASSED (0 ERRORS) <<<");
    else
      $display(" >>> TESTBENCH FAILED WITH %0d ERRORS <<<", err_count);
    $display("==================================================================");

    $finish;
  end

endmodule

