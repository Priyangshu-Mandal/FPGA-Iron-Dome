`timescale 1ns/1ps

// =============================================================================
// Module: obj_engine (Game Physics and Hit Detection)
// Purpose: Handles 6-turret fixed-point ballistics, gravity acceleration,
//          LFSR threat spawning, dynamic switch enables, and collision detection.
// 
// Details:
// - 6 Turrets at X = [45, 120, 160, 480, 520, 595] px.
// - Dynamic switch enable mapping via sw[5:0].
// - Parameters and coordinates centralized in turret_config.vh.
// - Newtonian Physics: Downward gravitational acceleration GRAVITY in Q10.6.
// =============================================================================
`include "turret_config.vh"

module obj_engine (
  input         clk, rst, frame_tick,
  input  [31:0] lfsr,               // Random bits from LFSR
  input  [5:0]  sw,                 // Lower 6 switches: Turret Enables (SW[5:0])
  input         launch, ack,        // Control signals from MMIO
  input  [2:0]  turret_sel,         // 0..5: Turret Selection
  input  signed [15:0] cmd_vx, cmd_vy, // Commanded velocity from MMIO
  output reg signed [16:0] thr_x, thr_y,
  output reg signed [15:0] thr_vx, thr_vy,
  output reg    thr_alive,
  output reg [5:0] int_alive,
  output wire   int_any_alive,
  output reg signed [16:0] int0_x, int0_y,
  output reg signed [16:0] int1_x, int1_y,
  output reg signed [16:0] int2_x, int2_y,
  output reg signed [16:0] int3_x, int3_y,
  output reg signed [16:0] int4_x, int4_y,
  output reg signed [16:0] int5_x, int5_y,
  output reg    hit, miss,
  output reg [15:0] score, frame_cnt,
  output reg [15:0] total_count, ignored_count, miss_count,
  output wire [5:0] cooldown_active,
  output wire   cooldown_any_active
);
  localparam signed [16:0] POS_T0_X  = `TURRET_0_X_FP;
  localparam signed [16:0] POS_T1_X  = `TURRET_1_X_FP;
  localparam signed [16:0] POS_T2_X  = `TURRET_2_X_FP;
  localparam signed [16:0] POS_T3_X  = `TURRET_3_X_FP;
  localparam signed [16:0] POS_T4_X  = `TURRET_4_X_FP;
  localparam signed [16:0] POS_T5_X  = `TURRET_5_X_FP;
  localparam signed [16:0] POS_BASE_Y = `TURRET_Y_FP;
  localparam signed [15:0] GRAVITY   = `BALLISTIC_GRAVITY;

  reg signed [15:0] int0_vx, int0_vy;
  reg signed [15:0] int1_vx, int1_vy;
  reg signed [15:0] int2_vx, int2_vy;
  reg signed [15:0] int3_vx, int3_vy;
  reg signed [15:0] int4_vx, int4_vy;
  reg signed [15:0] int5_vx, int5_vy;

  assign int_any_alive = |int_alive;

  // --- 1 MS COOLDOWN TIMERS PER TURRET (100,000 cycles at 100 MHz) ---
  reg [16:0] cd0_timer, cd1_timer, cd2_timer, cd3_timer, cd4_timer, cd5_timer;
  assign cooldown_active[0] = (cd0_timer != 17'd0);
  assign cooldown_active[1] = (cd1_timer != 17'd0);
  assign cooldown_active[2] = (cd2_timer != 17'd0);
  assign cooldown_active[3] = (cd3_timer != 17'd0);
  assign cooldown_active[4] = (cd4_timer != 17'd0);
  assign cooldown_active[5] = (cd5_timer != 17'd0);
  assign cooldown_any_active = |cooldown_active;
