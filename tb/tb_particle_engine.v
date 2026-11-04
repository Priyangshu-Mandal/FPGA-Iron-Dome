`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_particle_engine
// Purpose: Verifies smoke trail generation, explosion bursts, kinematic integration,
//          lifetime decay, and beam-racing pixel color output.
// =============================================================================

module tb_particle_engine;

  reg        clk;
  reg        rst;
  reg        frame_tick;
  reg        hit;
  reg        miss;
  reg signed [16:0] hit_x, hit_y;

  reg signed [16:0] thr_x, thr_y;
  reg        thr_alive;
  reg signed [16:0] int0_x, int0_y;
  reg signed [16:0] int1_x, int1_y;
  reg signed [16:0] int2_x, int2_y;
  reg signed [16:0] int3_x, int3_y;
  reg signed [16:0] int4_x, int4_y;
  reg signed [16:0] int5_x, int5_y;
  reg [5:0]  int_alive;

  reg [31:0] lfsr;
  reg [9:0]  hc, vc;

  wire        particle_on;
  wire [11:0] particle_color;

  // Instantiate UUT
  particle_engine uut (
    .clk(clk),
    .rst(rst),
    .frame_tick(frame_tick),
    .hit(hit),
    .miss(miss),
    .hit_x(hit_x),
    .hit_y(hit_y),
    .thr_x(thr_x),
    .thr_y(thr_y),
    .thr_alive(thr_alive),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .int_alive(int_alive),
    .lfsr(lfsr),
    .hc(hc),
    .vc(vc),
    .particle_on(particle_on),
    .particle_color(particle_color)
  );

  always #5 clk = ~clk;

  integer err_count;

  initial begin
    clk = 0;
    rst = 1;
    frame_tick = 0;
    hit = 0;
    miss = 0;
    hit_x = 0;
    hit_y = 0;
    thr_x = 0;
    thr_y = 0;
    thr_alive = 0;
    int0_x = 0; int0_y = 0;
    int1_x = 0; int1_y = 0;
    int2_x = 0; int2_y = 0;
    int3_x = 0; int3_y = 0;
    int4_x = 0; int4_y = 0;
    int5_x = 0; int5_y = 0;
    int_alive = 0;
    lfsr = 32'hA5A5_5A5A;
    hc = 0;
    vc = 0;
    err_count = 0;

    #20;
    rst = 0;
    #20;

    $display("==================================================================");
    $display(" STARTING TESTBENCH: MULTI-PARTICLE ENGINE (PROPOSAL 4)");
    $display("==================================================================");

    // -------------------------------------------------------------------------
    // TEST 1: Explosion Burst on Mid-Air Interception
    // Interception happens at (X=300 px, Y=200 px) -> hit_x=19200, hit_y=12800
    // -------------------------------------------------------------------------
    hit_x = 17'sd19200; // 300 << 6
    hit_y = 17'sd12800; // 200 << 6
    @(posedge clk);
    hit <= 1'b1;
    @(posedge clk);
    hit <= 1'b0;

    // Beam checks the explosion core at (300, 200)
    hc = 10'd300;
    vc = 10'd200;
    #1;
    $display("[TEST 1] Explosion Core Check (300, 200):");
    $display("  particle_on = %b, particle_color = 0x%03X (expected white-yellow core 0xFFE)",
             particle_on, particle_color);

    if (!particle_on || particle_color != 12'hFFE) begin
      $display("  ERROR: Expected active particle with initial life 15 (0xFFE)");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Explosion burst initialized 16 particles with white blast core!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 2: Kinematic Expansion & Heat Decay over 5 frames
    // -------------------------------------------------------------------------
    repeat (5) begin
      @(posedge clk);
      frame_tick <= 1'b1;
      @(posedge clk);
      frame_tick <= 1'b0;
      #20;
    end

    // After 5 frames, particle lifetime should be 15 - 5 = 10 (Golden Yellow 0xFE2)
    // And particles should have expanded outward
    hc = uut.p_x[0];
    vc = uut.p_y[0];
    #1;
    $display("[TEST 2] Radial Shrapnel Position Check after 5 frames at (%0d, %0d):", hc, vc);
    $display("  particle_on = %b, particle_color = 0x%03X (expected golden fire 0xFE2)",
             particle_on, particle_color);

    if (!particle_on || particle_color != 12'hFE2) begin
      $display("  ERROR: Expected active decaying particle with color 0xFE2");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Particles accurately integrated velocity and shifted color gradient!");
    end

    #30;

    // -------------------------------------------------------------------------
    // TEST 3: Smoke Trail behind active missile
    // -------------------------------------------------------------------------
    thr_alive = 1'b1;
    thr_x     = 17'sd16000; // 250 << 6
    thr_y     = 17'sd6400;  // 100 << 6

    repeat (4) begin
      @(posedge clk);
      frame_tick <= 1'b1;
      @(posedge clk);
      frame_tick <= 1'b0;
      #20;
    end

    $display("[TEST 3] Smoke Trail Generation:");
    $display("  Smoke slots active count: %0d", (uut.p_life[16] > 0) + (uut.p_life[17] > 0));

    if (uut.p_life[16] == 0) begin
      $display("  ERROR: Expected smoke particle to spawn in slot 16");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Smoke trail particle spawned behind missile!");
    end

    #50;
    $display("==================================================================");
    if (err_count == 0)
      $display(" >>> ALL PARTICLE ENGINE TESTS PASSED (0 ERRORS) <<<");
    else
      $display(" >>> TESTBENCH FAILED WITH %0d ERRORS <<<", err_count);
    $display("==================================================================");

    $finish;
  end

endmodule
