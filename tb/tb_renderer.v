`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_renderer
// Target   : Unit verification of beam-racing procedural video compositor
// =============================================================================
`include "turret_config.vh"

module tb_renderer;

  reg  [9:0] hc, vc;
  reg  [15:0] sw;
  reg  signed [16:0] thr_x, thr_y;
  reg  signed [16:0] thr1_x, thr1_y, thr2_x, thr2_y, thr3_x, thr3_y, thr4_x, thr4_y;
  reg  [4:0] t_alive;
  reg  signed [16:0] int0_x, int0_y;
  reg  signed [16:0] int1_x, int1_y;
  reg  signed [16:0] int2_x, int2_y;
  reg  signed [16:0] int3_x, int3_y;
  reg  signed [16:0] int4_x, int4_y;
  reg  signed [16:0] int5_x, int5_y;
  reg        thr_alive;
  reg  [5:0] int_alive;
  reg        particle_on;
  reg  [11:0] particle_color;
  reg  signed [16:0] exp_x, exp_y;
  reg  [4:0] exp_timer;
  wire [11:0] color;

  // Instantiate beam-racing renderer
  renderer uut (
    .hc(hc), .vc(vc),
    .sw(sw),
    .thr_x(thr_x), .thr_y(thr_y),
    .thr1_x(thr1_x), .thr1_y(thr1_y),
    .thr2_x(thr2_x), .thr2_y(thr2_y),
    .thr3_x(thr3_x), .thr3_y(thr3_y),
    .thr4_x(thr4_x), .thr4_y(thr4_y),
    .t_alive(t_alive),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .thr_alive(thr_alive),
    .int_alive(int_alive),
    .particle_on(particle_on),
    .particle_color(particle_color),
    .exp_x(exp_x), .exp_y(exp_y),
    .exp_timer(exp_timer),
    .color(color)
  );

  integer err_count = 0;

  initial begin
    $display("=== STARTING tb_renderer UNIT VERIFICATION ===");

    // Default inputs
    hc = 10'd0; vc = 10'd0;
    sw = 16'h003F;
    thr_alive = 1'b0;
    t_alive = 5'b0;
    int_alive = 6'b000000;
    particle_on = 1'b0;
    particle_color = 12'h000;
    thr_x = 17'sd0; thr_y = 17'sd0;
    thr1_x = 17'sd0; thr1_y = 17'sd0;
    thr2_x = 17'sd0; thr2_y = 17'sd0;
    thr3_x = 17'sd0; thr3_y = 17'sd0;
    thr4_x = 17'sd0; thr4_y = 17'sd0;
    int0_x = 17'sd0; int0_y = 17'sd0;
    int1_x = 17'sd0; int1_y = 17'sd0;
    int2_x = 17'sd0; int2_y = 17'sd0;
    int3_x = 17'sd0; int3_y = 17'sd0;
    int4_x = 17'sd0; int4_y = 17'sd0;
    int5_x = 17'sd0; int5_y = 17'sd0;
    exp_x = 17'sd0;  exp_y = 17'sd0;
    exp_timer = 5'd0;

    #10;

    // Test 1: Deep Navy Sky Background in upper region (hc=100, vc=50)
    hc = 10'd100; vc = 10'd50;
    #10;
    if (color != 12'h012) begin
      $display("[FAIL] Sky background color mismatch: exp=0x012, got=0x%03h", color);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Sky background pixel verified: 0x%03h", color);
    end

    // Test 2: Ground rendering (vc >= 472)
    hc = 10'd100; vc = 10'd475;
    #10;
    if (color != 12'h2A2) begin
      $display("[FAIL] Ground color mismatch: exp=0x2A2, got=0x%03h", color);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Ground plane pixel verified: 0x%03h", color);
    end

    // Test 3: Threat Missile Bounding Box Priority over Sky
    thr_x = 17'sd12800; // 200 << 6
    thr_y = 17'sd9600;  // 150 << 6
    thr_alive = 1'b1;
    hc = 10'd200; vc = 10'd150;
    #10;
    if (color != 12'hF22 && color != 12'hFFA) begin
      $display("[FAIL] Threat missile not rendered on pixel (200, 150)!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Threat missile sprite rendered with color 0x%03h", color);
    end

    // Test 4: Particle Layer rendering (shrapnel / smoke over sky)
    thr_alive = 1'b0;
    hc = 10'd250; vc = 10'd180;
    particle_on = 1'b1;
    particle_color = 12'hF70; // Orange explosion debris
    #10;
    if (color != 12'hF70) begin
      $display("[FAIL] Particle color mismatch: exp=0xF70, got=0x%03h", color);
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Hardware particle layer rendered with color 0x%03h", color);
    end
    particle_on = 1'b0;

    // Test 5: Interceptor 0 rendering priority
    int0_x = 17'sd19200; // 300 << 6
    int0_y = 17'sd12800; // 200 << 6
    int_alive = 6'b000001;
    hc = 10'd300; vc = 10'd200;
    #10;
    if (color != 12'h2FF && color != 12'hFFF) begin
      $display("[FAIL] Interceptor rocket 0 not visible on beam trace!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Interceptor rocket 0 sprite rendered with color 0x%03h", color);
    end

    // Test 6: Explosion Debris & Fireball Sprite rendering
    exp_x = 17'sd12800; // 200 << 6
    exp_y = 17'sd9600;  // 150 << 6
    exp_timer = 5'd20;  // active explosion
    hc = 10'd200; vc = 10'd150;
    #10;
    if (color == 12'h012) begin
      $display("[FAIL] Explosion sprite not visible at center pixel (200, 150)!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Explosion fireball sprite verified with color 0x%03h", color);
    end

    // Final Summary
    $display("================================================================================");
    if (err_count == 0) begin
      $display(">>> ALL RENDERER BEAM-RACING UNIT TESTS PASSED <<<");
    end else begin
      $display(">>> RENDERER VERIFICATION FAILED WITH %0d ERRORS <<<", err_count);
    end
    $display("================================================================================");
    $finish;
  end

endmodule
