`timescale 1ns/1ps

// =============================================================================
// Module: turret_dispatcher
// Purpose: Dedicated 1-cycle parallel cost optimizer and auto-dispatcher that
//          simultaneously evaluates all 6 defense batteries, checks availability,
//          calculates Euclidean ground distance, and selects the optimal turret.
//
// Battery Coordinates (matching rtl/turret_config.vh and obj_engine.v):
// - Turret 0:  45 px (Q10.6: 2880)
// - Turret 1: 120 px (Q10.6: 7680)
// - Turret 2: 160 px (Q10.6: 10240)
// - Turret 3: 480 px (Q10.6: 30720)
// - Turret 4: 520 px (Q10.6: 33280)
// - Turret 5: 595 px (Q10.6: 38080)
//
// Availability Conditions for Battery k:
// - Physical slide switch enabled: sw[k] == 1
// - Not currently reloading: cooldown_active[k] == 0
// - No interceptor currently in flight: int_alive[k] == 0
//
// Latency:
// - Parallel 3-level comparator tree completes in exactly 1 clock cycle.
// =============================================================================

module turret_dispatcher #(
  parameter signed [16:0] TURRET_X0 = 17'sd2880,  //  45 << 6
  parameter signed [16:0] TURRET_X1 = 17'sd7680,  // 120 << 6
  parameter signed [16:0] TURRET_X2 = 17'sd10240, // 160 << 6
  parameter signed [16:0] TURRET_X3 = 17'sd30720, // 480 << 6
  parameter signed [16:0] TURRET_X4 = 17'sd33280, // 520 << 6
  parameter signed [16:0] TURRET_X5 = 17'sd38080  // 595 << 6
)(
  input wire        clk,
  input wire        rst,
  input wire        en,

  // Target coordinates (Q10.6)
  input wire signed [16:0] target_x,

  // Battery availability inputs from board switches and obj_engine.v
  input wire [5:0]  sw,              // Board slide switches SW[5:0]
  input wire [5:0]  cooldown_active, // Per-turret reload cooldown flags
  input wire [5:0]  int_alive,       // Per-turret in-flight flags

  // Dispatch results
  output reg [2:0]  best_turret,     // Index 0..5 of optimal battery
  output reg [16:0] best_dist,       // Absolute distance to chosen battery
  output reg        turret_available,// 1 if at least one battery is available
  output reg        valid            // 1-cycle output strobe
);

  localparam [17:0] INF_COST = 18'h1FFFF;

  // 1. Availability mask
  wire [5:0] ready;
  assign ready[0] = sw[0] & ~cooldown_active[0] & ~int_alive[0];
  assign ready[1] = sw[1] & ~cooldown_active[1] & ~int_alive[1];
  assign ready[2] = sw[2] & ~cooldown_active[2] & ~int_alive[2];
  assign ready[3] = sw[3] & ~cooldown_active[3] & ~int_alive[3];
  assign ready[4] = sw[4] & ~cooldown_active[4] & ~int_alive[4];
  assign ready[5] = sw[5] & ~cooldown_active[5] & ~int_alive[5];

  // 2. Parallel distance calculation: dist_k = |target_x - TURRET_Xk|
  function [16:0] abs_dist;
    input signed [16:0] a;
    input signed [16:0] b;
    reg signed [17:0] diff;
    begin
      diff = $signed({a[16], a}) - $signed({b[16], b});
      abs_dist = diff[17] ? -diff[16:0] : diff[16:0];
    end
  endfunction

  wire [16:0] d0 = abs_dist(target_x, TURRET_X0);
  wire [16:0] d1 = abs_dist(target_x, TURRET_X1);
  wire [16:0] d2 = abs_dist(target_x, TURRET_X2);
  wire [16:0] d3 = abs_dist(target_x, TURRET_X3);
  wire [16:0] d4 = abs_dist(target_x, TURRET_X4);
  wire [16:0] d5 = abs_dist(target_x, TURRET_X5);

  // 3. Stage 1 Registers: Latched costs (Cycle 1)
  reg [17:0] r_cost0, r_cost1, r_cost2, r_cost3, r_cost4, r_cost5;
  reg        s1_valid;

  always @(posedge clk) begin
    if (rst) begin
      r_cost0  <= INF_COST;
      r_cost1  <= INF_COST;
      r_cost2  <= INF_COST;
      r_cost3  <= INF_COST;
      r_cost4  <= INF_COST;
      r_cost5  <= INF_COST;
      s1_valid <= 1'b0;
    end else if (en) begin
      r_cost0  <= ready[0] ? {1'b0, d0} : INF_COST;
      r_cost1  <= ready[1] ? {1'b0, d1} : INF_COST;
      r_cost2  <= ready[2] ? {1'b0, d2} : INF_COST;
      r_cost3  <= ready[3] ? {1'b0, d3} : INF_COST;
      r_cost4  <= ready[4] ? {1'b0, d4} : INF_COST;
      r_cost5  <= ready[5] ? {1'b0, d5} : INF_COST;
      s1_valid <= 1'b1;
    end else begin
      s1_valid <= 1'b0;
    end
  end

  // 4. Stage 2: Parallel 3-Level Comparator Tree on registered costs (Cycle 2)
  // Level 1: Pairwise comparisons (0 vs 1), (2 vs 3), (4 vs 5)
  wire cmp_01 = (r_cost1 < r_cost0);
  wire [17:0] cost_01 = cmp_01 ? r_cost1 : r_cost0;
  wire [2:0]  idx_01  = cmp_01 ? 3'd1   : 3'd0;

  wire cmp_23 = (r_cost3 < r_cost2);
  wire [17:0] cost_23 = cmp_23 ? r_cost3 : r_cost2;
  wire [2:0]  idx_23  = cmp_23 ? 3'd3   : 3'd2;

  wire cmp_45 = (r_cost5 < r_cost4);
  wire [17:0] cost_45 = cmp_45 ? r_cost5 : r_cost4;
  wire [2:0]  idx_45  = cmp_45 ? 3'd5   : 3'd4;

  // Level 2: Quad comparison (01 vs 23)
  wire cmp_0123 = (cost_23 < cost_01);
  wire [17:0] cost_0123 = cmp_0123 ? cost_23 : cost_01;
  wire [2:0]  idx_0123  = cmp_0123 ? idx_23  : idx_01;

  // Level 3: Final best selection across all 6
  wire cmp_final = (cost_45 < cost_0123);
  wire [17:0] final_best_cost = cmp_final ? cost_45 : cost_0123;
  wire [2:0]  final_best_idx  = cmp_final ? idx_45  : idx_0123;

  // Synchronous register outputs (2 clock cycles total latency)
  always @(posedge clk) begin
    if (rst) begin
      best_turret      <= 3'd0;
      best_dist        <= 17'd0;
      turret_available <= 1'b0;
      valid            <= 1'b0;
    end else if (s1_valid) begin
      valid            <= 1'b1;
      best_turret      <= final_best_idx;
      best_dist        <= final_best_cost[16:0];
      turret_available <= (final_best_cost != INF_COST);
    end else begin
      valid            <= 1'b0;
    end
  end

endmodule

