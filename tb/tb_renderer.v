`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_renderer
// Target   : Unit verification of beam-racing procedural video compositor
// =============================================================================
`include "turret_config.vh"

module tb_renderer;

  reg  [9:0] hc, vc;
  reg  [5:0] sw;
  reg  signed [16:0] thr_x, thr_y;
  reg  signed [16:0] int0_x, int0_y;
  reg  signed [16:0] int1_x, int1_y;
  reg  signed [16:0] int2_x, int2_y;
  reg  signed [16:0] int3_x, int3_y;
  reg  signed [16:0] int4_x, int4_y;
  reg  signed [16:0] int5_x, int5_y;
  reg        thr_alive;
  reg  [5:0] int_alive;
  wire [11:0] color;

  // Instantiate beam-racing renderer
  renderer uut (
    .hc(hc), .vc(vc),
    .sw(sw),
    .thr_x(thr_x), .thr_y(thr_y),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .thr_alive(thr_alive),
    .int_alive(int_alive),
    .color(color)
  );

  integer err_count = 0;

  initial begin
    $display("=== STARTING tb_renderer UNIT VERIFICATION ===");

    // Default inputs
    hc = 10'd0; vc = 10'd0;
    sw = 6'b111111;
    thr_alive = 1'b0;
    int_alive = 6'b000000;
    thr_x = 17'sd0; thr_y = 17'sd0;
    int0_x = 17'sd0; int0_y = 17'sd0;
    int1_x = 17'sd0; int1_y = 17'sd0;
    int2_x = 17'sd0; int2_y = 17'sd0;
    int3_x = 17'sd0; int3_y = 17'sd0;
    int4_x = 17'sd0; int4_y = 17'sd0;
    int5_x = 17'sd0; int5_y = 17'sd0;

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
    // Place threat at pixel (200, 150) in Q10.6 format: 200 << 6 = 12800, 150 << 6 = 9600
    thr_x = 17'sd12800;
    thr_y = 17'sd9600;
    thr_alive = 1'b1;
    hc = 10'd200; vc = 10'd150;
    #10;
    if (color == 12'h012) begin
      $display("[FAIL] Threat missile not rendered on pixel (200, 150)!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Threat missile sprite rendered with color 0x%03h", color);
    end

    // Test 4: Threat deactivated (thr_alive = 0) reverts to sky background
    thr_alive = 1'b0;
    #10;
    if (color != 12'h012) begin
      $display("[FAIL] Inactive threat pixel did not revert to background!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Inactive threat successfully cleared back to sky background.");
    end

    // Test 5: Interceptor 0 rendering priority
    int0_x = 17'sd19200; // 300 << 6
    int0_y = 17'sd12800; // 200 << 6
    int_alive = 6'b000001;
    hc = 10'd300; vc = 10'd200;
    #10;
    if (color == 12'h012) begin
      $display("[FAIL] Interceptor rocket 0 not visible on beam trace!");
      err_count = err_count + 1;
    end else begin
      $display("[PASS] Interceptor rocket 0 sprite rendered with color 0x%03h", color);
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
