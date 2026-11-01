`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_turret_dispatcher
// Purpose: Verifies parallel 6-channel cost optimizer, availability masking,
//          and 1-cycle best turret dispatching.
// =============================================================================

module tb_turret_dispatcher;

  reg        clk;
  reg        rst;
  reg        en;
  reg signed [16:0] target_x;
  reg [5:0]  sw;
  reg [5:0]  cooldown_active;
  reg [5:0]  int_alive;

  wire [2:0]  best_turret;
  wire [16:0] best_dist;
  wire        turret_available;
  wire        valid;

  // Instantiate UUT
  turret_dispatcher uut (
    .clk(clk),
    .rst(rst),
    .en(en),
    .target_x(target_x),
    .sw(sw),
    .cooldown_active(cooldown_active),
    .int_alive(int_alive),
    .best_turret(best_turret),
    .best_dist(best_dist),
    .turret_available(turret_available),
    .valid(valid)
  );

  always #5 clk = ~clk;

  integer err_count;

  initial begin
    clk = 0;
    rst = 1;
    en = 0;
    target_x = 0;
    sw = 6'b111111; // All 6 enabled
    cooldown_active = 6'b000000; // None cooling down
    int_alive = 6'b000000; // None in flight
    err_count = 0;

    #20;
    rst = 0;
    #20;

    $display("==================================================================");
    $display(" STARTING TESTBENCH: TURRET DISPATCHER ACCELERATOR");
    $display("==================================================================");

    // -------------------------------------------------------------------------
    // TEST 1: Target at 150 px (9600 in Q10.6).
    // Closest should be Turret 2 (160 px / 10240, distance = 10 px = 640).
    // Turret 1 is at 120 px (distance = 30 px = 1920).
    // -------------------------------------------------------------------------
    target_x = 17'sd9600; // 150 << 6
    @(posedge clk);
    en <= 1'b1;
    @(posedge clk);
    en <= 1'b0;

    while (!valid) @(posedge clk);
    $display("[TEST 1] Target at 150 px:");
    $display("  best_turret = %0d, best_dist = %0d (px: %0d), available = %0b",
             best_turret, best_dist, best_dist >>> 6, turret_available);

    if (best_turret != 3'd2 || !turret_available || (best_dist >>> 6) != 10) begin
      $display("  ERROR: Expected Turret 2 with distance 10 px");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Correctly selected closest battery Turret 2!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 2: Same target at 150 px, but Turret 2 is in-flight (int_alive[2] = 1)
    // Next closest should be Turret 1 (120 px, dist = 30 px = 1920).
    // -------------------------------------------------------------------------
    int_alive[2] = 1'b1;
    @(posedge clk);
    en <= 1'b1;
    @(posedge clk);
    en <= 1'b0;

    while (!valid) @(posedge clk);
    $display("[TEST 2] Turret 2 busy with missile in flight:");
    $display("  best_turret = %0d, best_dist = %0d (px: %0d), available = %0b",
             best_turret, best_dist, best_dist >>> 6, turret_available);

    if (best_turret != 3'd1 || !turret_available || (best_dist >>> 6) != 30) begin
      $display("  ERROR: Expected Turret 1 with distance 30 px");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Correctly bypassed busy turret and routed to Turret 1!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 3: All turrets disabled via switches (sw = 6'b000000)
    // -------------------------------------------------------------------------
    sw = 6'b000000;
    @(posedge clk);
    en <= 1'b1;
    @(posedge clk);
    en <= 1'b0;

    while (!valid) @(posedge clk);
    $display("[TEST 3] All turrets disabled:");
    $display("  turret_available = %0b", turret_available);

    if (turret_available) begin
      $display("  ERROR: Expected turret_available = 0");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Correctly reported no batteries available!");
    end

    #50;
    $display("==================================================================");
    if (err_count == 0)
      $display(" >>> ALL TURRET DISPATCHER TESTS PASSED (0 ERRORS) <<<");
    else
      $display(" >>> TESTBENCH FAILED WITH %0d ERRORS <<<", err_count);
    $display("==================================================================");

    $finish;
  end

endmodule

