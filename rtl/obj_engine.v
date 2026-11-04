`timescale 1ns/1ps

// =============================================================================
// Module: obj_engine (Game Physics and Hit Detection)
// Purpose: Handles 6-turret fixed-point ballistics, gravity acceleration,
//          LFSR threat spawning, dynamic switch enables, and collision detection.
// 
// Details:
// - 6 Turrets at X = [45, 120, 160, 480, 520, 595] px.
// - Dynamic switch enable mapping via sw[5:0].
// - Multi-Threat Raid Mode via sw[15] (V10 pin on Nexys A7):
//     sw[15] == 0: 1 threat at a time (sequential firing baseline).
//     sw[15] == 1: 1 to 5 simultaneous threats (concurrent turret salvo firing).
// - Parameters and coordinates centralized in turret_config.vh.
// - Newtonian Physics: Downward gravitational acceleration GRAVITY in Q10.6.
// =============================================================================
`include "turret_config.vh"

module obj_engine (
  input         clk, rst, frame_tick,
  input  [31:0] lfsr,               // Random bits from LFSR
  input  [15:0] sw,                 // SW[5:0] Turrets, SW[15] Multi-Threat Raid Mode (V10)
  input         launch, ack,        // Control signals from MMIO
  input  [2:0]  turret_sel,         // 0..5: Turret Selection
  input  signed [15:0] cmd_vx, cmd_vy, // Commanded velocity from MMIO
  output reg signed [16:0] thr_x, thr_y,
  output reg signed [15:0] thr_vx, thr_vy,
  output reg    thr_alive,
  output wire [4:0] t_alive,
  output wire signed [16:0] t0_x, t0_y, t1_x, t1_y, t2_x, t2_y, t3_x, t3_y, t4_x, t4_y,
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
  output wire   cooldown_any_active,
  output reg signed [16:0] exp_x, exp_y,
  output reg [4:0] exp_timer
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

  // --- 5 THREAT STORAGE & OUTPUT BUSES ---
  reg signed [16:0] t_x  [0:4];
  reg signed [16:0] t_y  [0:4];
  reg signed [15:0] t_vx [0:4];
  reg signed [15:0] t_vy [0:4];
  reg [4:0]         t_act;
  reg [2:0]         tgt_idx;

  assign t_alive = t_act;
  assign t0_x = t_x[0]; assign t0_y = t_y[0];
  assign t1_x = t_x[1]; assign t1_y = t_y[1];
  assign t2_x = t_x[2]; assign t2_y = t_y[2];
  assign t3_x = t_x[3]; assign t3_y = t_y[3];
  assign t4_x = t_x[4]; assign t4_y = t_y[4];

  // Helper to find next active threat target index
  function [2:0] get_next_tgt;
    input [2:0] cur;
    input [4:0] act;
    begin
      if (act == 5'b0) get_next_tgt = 3'd0;
      else if (act[(cur + 3'd1) % 5]) get_next_tgt = (cur + 3'd1) % 5;
      else if (act[(cur + 3'd2) % 5]) get_next_tgt = (cur + 3'd2) % 5;
      else if (act[(cur + 3'd3) % 5]) get_next_tgt = (cur + 3'd3) % 5;
      else if (act[(cur + 3'd4) % 5]) get_next_tgt = (cur + 3'd4) % 5;
      else get_next_tgt = cur;
    end
  endfunction

  // Multiplex currently targeted threat to MMIO / CPU
  always @(posedge clk) begin
    if (rst) begin
      thr_x     <= 17'sd0;
      thr_y     <= 17'sd0;
      thr_vx    <= 16'sd0;
      thr_vy    <= 16'sd0;
      thr_alive <= 1'b0;
      tgt_idx   <= 3'd0;
    end else begin
      thr_alive <= |t_act;
      if (sw[15]) begin
        if (launch || (ack && !hit && !miss)) begin
          tgt_idx <= get_next_tgt(tgt_idx, t_act);
        end else if (!t_act[tgt_idx] && (|t_act)) begin
          tgt_idx <= get_next_tgt(tgt_idx, t_act);
        end
      end else begin
        tgt_idx <= 3'd0;
      end

      case (tgt_idx)
        3'd0: begin thr_x <= t_x[0]; thr_y <= t_y[0]; thr_vx <= t_vx[0]; thr_vy <= t_vy[0]; end
        3'd1: begin thr_x <= t_x[1]; thr_y <= t_y[1]; thr_vx <= t_vx[1]; thr_vy <= t_vy[1]; end
        3'd2: begin thr_x <= t_x[2]; thr_y <= t_y[2]; thr_vx <= t_vx[2]; thr_vy <= t_vy[2]; end
        3'd3: begin thr_x <= t_x[3]; thr_y <= t_y[3]; thr_vx <= t_vx[3]; thr_vy <= t_vy[3]; end
        default: begin thr_x <= t_x[4]; thr_y <= t_y[4]; thr_vx <= t_vx[4]; thr_vy <= t_vy[4]; end
      endcase
    end
  end

  // --- NEXT POSITION CALCULATION ---
  wire signed [16:0] t_nx [0:4];
  wire signed [16:0] t_ny [0:4];
  assign t_nx[0] = t_x[0] + {t_vx[0][15], t_vx[0]};
  assign t_ny[0] = t_y[0] + {t_vy[0][15], t_vy[0]};
  assign t_nx[1] = t_x[1] + {t_vx[1][15], t_vx[1]};
  assign t_ny[1] = t_y[1] + {t_vy[1][15], t_vy[1]};
  assign t_nx[2] = t_x[2] + {t_vx[2][15], t_vx[2]};
  assign t_ny[2] = t_y[2] + {t_vy[2][15], t_vy[2]};
  assign t_nx[3] = t_x[3] + {t_vx[3][15], t_vx[3]};
  assign t_ny[3] = t_y[3] + {t_vy[3][15], t_vy[3]};
  assign t_nx[4] = t_x[4] + {t_vx[4][15], t_vx[4]};
  assign t_ny[4] = t_y[4] + {t_vy[4][15], t_vy[4]};

  wire signed [16:0] int0_nx = int0_x + {int0_vx[15], int0_vx};
  wire signed [16:0] int0_ny = int0_y + {int0_vy[15], int0_vy};
  wire signed [16:0] int1_nx = int1_x + {int1_vx[15], int1_vx};
  wire signed [16:0] int1_ny = int1_y + {int1_vy[15], int1_vy};
  wire signed [16:0] int2_nx = int2_x + {int2_vx[15], int2_vx};
  wire signed [16:0] int2_ny = int2_y + {int2_vy[15], int2_vy};
  wire signed [16:0] int3_nx = int3_x + {int3_vx[15], int3_vx};
  wire signed [16:0] int3_ny = int3_y + {int3_vy[15], int3_vy};
  wire signed [16:0] int4_nx = int4_x + {int4_vx[15], int4_vx};
  wire signed [16:0] int4_ny = int4_y + {int4_vy[15], int4_vy};
  wire signed [16:0] int5_nx = int5_x + {int5_vx[15], int5_vx};
  wire signed [16:0] int5_ny = int5_y + {int5_vy[15], int5_vy};

  // --- HIT DETECTION PIPELINING ---
  wire signed [10:0] tpx [0:4];
  wire signed [10:0] tpy [0:4];
  assign tpx[0] = t_x[0][16:6]; assign tpy[0] = t_y[0][16:6];
  assign tpx[1] = t_x[1][16:6]; assign tpy[1] = t_y[1][16:6];
  assign tpx[2] = t_x[2][16:6]; assign tpy[2] = t_y[2][16:6];
  assign tpx[3] = t_x[3][16:6]; assign tpy[3] = t_y[3][16:6];
  assign tpx[4] = t_x[4][16:6]; assign tpy[4] = t_y[4][16:6];

  wire signed [10:0] ipx0 = int0_x[16:6], ipy0 = int0_y[16:6];
  wire signed [10:0] ipx1 = int1_x[16:6], ipy1 = int1_y[16:6];
  wire signed [10:0] ipx2 = int2_x[16:6], ipy2 = int2_y[16:6];
  wire signed [10:0] ipx3 = int3_x[16:6], ipy3 = int3_y[16:6];
  wire signed [10:0] ipx4 = int4_x[16:6], ipy4 = int4_y[16:6];
  wire signed [10:0] ipx5 = int5_x[16:6], ipy5 = int5_y[16:6];

  function is_hit_dist;
    input signed [10:0] tx, ty, ix, iy;
    reg signed [11:0] dx, dy;
    begin
      dx = tx - ix;
      dy = ty - iy;
      is_hit_dist = (dx > -12'sd12 && dx < 12'sd12) && (dy > -12'sd12 && dy < 12'sd12);
    end
  endfunction

  reg [5:0] r_t_hit [0:4];

  always @(posedge clk) begin
    if (rst) begin
      r_t_hit[0] <= 6'b0; r_t_hit[1] <= 6'b0; r_t_hit[2] <= 6'b0;
      r_t_hit[3] <= 6'b0; r_t_hit[4] <= 6'b0;
    end else begin
      r_t_hit[0][0] <= t_act[0] && int_alive[0] && is_hit_dist(tpx[0], tpy[0], ipx0, ipy0);
      r_t_hit[0][1] <= t_act[0] && int_alive[1] && is_hit_dist(tpx[0], tpy[0], ipx1, ipy1);
      r_t_hit[0][2] <= t_act[0] && int_alive[2] && is_hit_dist(tpx[0], tpy[0], ipx2, ipy2);
      r_t_hit[0][3] <= t_act[0] && int_alive[3] && is_hit_dist(tpx[0], tpy[0], ipx3, ipy3);
      r_t_hit[0][4] <= t_act[0] && int_alive[4] && is_hit_dist(tpx[0], tpy[0], ipx4, ipy4);
      r_t_hit[0][5] <= t_act[0] && int_alive[5] && is_hit_dist(tpx[0], tpy[0], ipx5, ipy5);

      r_t_hit[1][0] <= t_act[1] && int_alive[0] && is_hit_dist(tpx[1], tpy[1], ipx0, ipy0);
      r_t_hit[1][1] <= t_act[1] && int_alive[1] && is_hit_dist(tpx[1], tpy[1], ipx1, ipy1);
      r_t_hit[1][2] <= t_act[1] && int_alive[2] && is_hit_dist(tpx[1], tpy[1], ipx2, ipy2);
      r_t_hit[1][3] <= t_act[1] && int_alive[3] && is_hit_dist(tpx[1], tpy[1], ipx3, ipy3);
      r_t_hit[1][4] <= t_act[1] && int_alive[4] && is_hit_dist(tpx[1], tpy[1], ipx4, ipy4);
      r_t_hit[1][5] <= t_act[1] && int_alive[5] && is_hit_dist(tpx[1], tpy[1], ipx5, ipy5);

      r_t_hit[2][0] <= t_act[2] && int_alive[0] && is_hit_dist(tpx[2], tpy[2], ipx0, ipy0);
      r_t_hit[2][1] <= t_act[2] && int_alive[1] && is_hit_dist(tpx[2], tpy[2], ipx1, ipy1);
      r_t_hit[2][2] <= t_act[2] && int_alive[2] && is_hit_dist(tpx[2], tpy[2], ipx2, ipy2);
      r_t_hit[2][3] <= t_act[2] && int_alive[3] && is_hit_dist(tpx[2], tpy[2], ipx3, ipy3);
      r_t_hit[2][4] <= t_act[2] && int_alive[4] && is_hit_dist(tpx[2], tpy[2], ipx4, ipy4);
      r_t_hit[2][5] <= t_act[2] && int_alive[5] && is_hit_dist(tpx[2], tpy[2], ipx5, ipy5);

      r_t_hit[3][0] <= t_act[3] && int_alive[0] && is_hit_dist(tpx[3], tpy[3], ipx0, ipy0);
      r_t_hit[3][1] <= t_act[3] && int_alive[1] && is_hit_dist(tpx[3], tpy[3], ipx1, ipy1);
      r_t_hit[3][2] <= t_act[3] && int_alive[2] && is_hit_dist(tpx[3], tpy[3], ipx2, ipy2);
      r_t_hit[3][3] <= t_act[3] && int_alive[3] && is_hit_dist(tpx[3], tpy[3], ipx3, ipy3);
      r_t_hit[3][4] <= t_act[3] && int_alive[4] && is_hit_dist(tpx[3], tpy[3], ipx4, ipy4);
      r_t_hit[3][5] <= t_act[3] && int_alive[5] && is_hit_dist(tpx[3], tpy[3], ipx5, ipy5);

      r_t_hit[4][0] <= t_act[4] && int_alive[0] && is_hit_dist(tpx[4], tpy[4], ipx0, ipy0);
      r_t_hit[4][1] <= t_act[4] && int_alive[4] && is_hit_dist(tpx[4], tpy[4], ipx1, ipy1);
      r_t_hit[4][2] <= t_act[4] && int_alive[4] && is_hit_dist(tpx[4], tpy[4], ipx2, ipy2);
      r_t_hit[4][3] <= t_act[4] && int_alive[4] && is_hit_dist(tpx[4], tpy[4], ipx3, ipy3);
      r_t_hit[4][4] <= t_act[4] && int_alive[4] && is_hit_dist(tpx[4], tpy[4], ipx4, ipy4);
      r_t_hit[4][5] <= t_act[4] && int_alive[4] && is_hit_dist(tpx[4], tpy[4], ipx5, ipy5);
    end
  end

  // --- DOME & TURRET BREACH DETECTION PIPELINING ---
  function in_turret_perimeter;
    input signed [10:0] px;
    in_turret_perimeter = (px >= 11'sd25  && px <= 11'sd65)  ||
                          (px >= 11'sd100 && px <= 11'sd140) ||
                          (px >= 11'sd140 && px <= 11'sd180) ||
                          (px >= 11'sd460 && px <= 11'sd500) ||
                          (px >= 11'sd530 && px <= 11'sd570) ||
                          (px >= 11'sd575 && px <= 11'sd615);
  endfunction

  wire [10:0] u_dx [0:4];
  wire [10:0] u_dy [0:4];
  assign u_dx[0] = (tpx[0] > 11'sd320) ? (tpx[0] - 11'sd320) : (11'sd320 - tpx[0]);
  assign u_dy[0] = (tpy[0] > 11'sd472) ? (tpy[0] - 11'sd472) : (11'sd472 - tpy[0]);
  assign u_dx[1] = (tpx[1] > 11'sd320) ? (tpx[1] - 11'sd320) : (11'sd320 - tpx[1]);
  assign u_dy[1] = (tpy[1] > 11'sd472) ? (tpy[1] - 11'sd472) : (11'sd472 - tpy[1]);
  assign u_dx[2] = (tpx[2] > 11'sd320) ? (tpx[2] - 11'sd320) : (11'sd320 - tpx[2]);
  assign u_dy[2] = (tpy[2] > 11'sd472) ? (tpy[2] - 11'sd472) : (11'sd472 - tpy[2]);
  assign u_dx[3] = (tpx[3] > 11'sd320) ? (tpx[3] - 11'sd320) : (11'sd320 - tpx[3]);
  assign u_dy[3] = (tpy[3] > 11'sd472) ? (tpy[3] - 11'sd472) : (11'sd472 - tpy[3]);
  assign u_dx[4] = (tpx[4] > 11'sd320) ? (tpx[4] - 11'sd320) : (11'sd320 - tpx[4]);
  assign u_dy[4] = (tpy[4] > 11'sd472) ? (tpy[4] - 11'sd472) : (11'sd472 - tpy[4]);

  // Stage 1 Registers
  reg [12:0] p_term_x [0:4];
  reg [12:0] p_term_y [0:4];
  reg [4:0]  p_dy_ok;
  reg [4:0]  p_turret_breach;

  // Stage 2 Registers
  reg [25:0] p_ellipse_metric [0:4];
  reg [4:0]  r_dome_breach;
  reg [4:0]  r_turret_breach;

  integer pgi;
  always @(posedge clk) begin
    if (rst) begin
      for (pgi = 0; pgi < 5; pgi = pgi + 1) begin
        p_term_x[pgi]         <= 13'd0;
        p_term_y[pgi]         <= 13'd0;
        p_ellipse_metric[pgi] <= 26'd0;
      end
      p_dy_ok         <= 5'b0;
      p_turret_breach <= 5'b0;
      r_dome_breach   <= 5'b0;
      r_turret_breach <= 5'b0;
    end else begin
      // Stage 1: Multiply terms
      for (pgi = 0; pgi < 5; pgi = pgi + 1) begin
        p_term_x[pgi]        <= u_dx[pgi] * 13'd22;
        p_term_y[pgi]        <= u_dy[pgi] * 13'd23;
        p_dy_ok[pgi]         <= (u_dy[pgi] <= 11'd220);
        p_turret_breach[pgi] <= in_turret_perimeter(tpx[pgi]) && (t_ny[pgi][16:6] >= 11'sd456);
      end
      // Stage 2: Ellipse metric sum of squares
      for (pgi = 0; pgi < 5; pgi = pgi + 1) begin
        p_ellipse_metric[pgi] <= (p_term_x[pgi] * p_term_x[pgi]) + (p_term_y[pgi] * p_term_y[pgi]);
        r_dome_breach[pgi]    <= t_act[pgi] && p_dy_ok[pgi] && (p_ellipse_metric[pgi] <= 26'd25603600);
        r_turret_breach[pgi]  <= t_act[pgi] && p_turret_breach[pgi];
      end
    end
  end

  function offscreen;
    input signed [10:0] px, py;
    offscreen = (px < -11'sd40) || (px > 11'sd680) || (py < -11'sd40);
  endfunction

  // --- ATTACKER TACTICAL THREAT GENERATOR (Sky & Flank Ingress) ---
  task gen_threat_params;
    input  [31:0] rnd;
    output signed [16:0] sx, sy;
    output signed [15:0] svx, svy;
    begin
      case (rnd[31:28])
        // Top Sky Drops
        4'h0, 4'h1, 4'h2, 4'h3: begin
          sx  = {1'b0, 10'd240 + {2'b0, rnd[6:0]} + {5'd0, rnd[11:8]}, 6'd0};
          sy  = 17'sd0;
          svx = {{7{rnd[18]}}, rnd[18:11], 1'b0};
          svy = 16'sd180 + {8'd0, rnd[28:21]};
        end
        4'h4, 4'h5: begin
          sx  = {1'b0, 10'd120 + {2'b0, rnd[6:0]}, 6'd0};
          sy  = 17'sd0;
          svx = 16'sd48 + {8'd0, rnd[17:11]};
          svy = 16'sd180 + {8'd0, rnd[28:21]};
        end
        4'h6, 4'h7: begin
          sx  = {1'b0, 10'd390 + {2'b0, rnd[6:0]}, 6'd0};
          sy  = 17'sd0;
          svx = -16'sd48 - {8'd0, rnd[17:11]};
          svy = 16'sd180 + {8'd0, rnd[28:21]};
        end
        // Left Flank Ingress (Outside left: X = -20 px, Y = 50..113 px)
        4'h8, 4'h9, 4'hA, 4'hB: begin
          sx  = -17'sd1280;
          sy  = {1'b0, 10'd50 + {4'd0, rnd[5:0]}, 6'd0};
          svx = 16'sd140 + {8'd0, rnd[17:11]};
          svy = 16'sd60  + {9'd0, rnd[27:21]};
        end
        // Right Flank Ingress (Outside right: X = +660 px, Y = 50..113 px)
        default: begin
          sx  = 17'sd42240;
          sy  = {1'b0, 10'd50 + {4'd0, rnd[5:0]}, 6'd0};
          svx = -16'sd140 - {8'd0, rnd[17:11]};
          svy = 16'sd60   + {9'd0, rnd[27:21]};
        end
      endcase
    end
  endtask

  reg signed [16:0] sp0_x, sp0_y, sp1_x, sp1_y, sp2_x, sp2_y, sp3_x, sp3_y, sp4_x, sp4_y;
  reg signed [15:0] sp0_vx, sp0_vy, sp1_vx, sp1_vy, sp2_vx, sp2_vy, sp3_vx, sp3_vy, sp4_vx, sp4_vy;

  always @* begin
    gen_threat_params(lfsr,                                           sp0_x, sp0_y, sp0_vx, sp0_vy);
    gen_threat_params({lfsr[15:0], lfsr[31:16]} ^ 32'hA5A5A5A5,       sp1_x, sp1_y, sp1_vx, sp1_vy);
    gen_threat_params({lfsr[7:0],  lfsr[31:8]}  ^ 32'h5A5A5A5A,       sp2_x, sp2_y, sp2_vx, sp2_vy);
    gen_threat_params({lfsr[23:0], lfsr[31:24]} ^ 32'h3C3C3C3C,       sp3_x, sp3_y, sp3_vx, sp3_vy);
    gen_threat_params(~lfsr ^ 32'hC3C3C3C3,                           sp4_x, sp4_y, sp4_vx, sp4_vy);
  end

  integer up_i;

  always @(posedge clk) begin
    if (rst) begin
      t_act <= 5'b0; int_alive <= 6'b0;
      hit <= 1'b0; miss <= 1'b0;
      score <= 16'd0; frame_cnt <= 16'd0;
      cd0_timer <= 17'd0; cd1_timer <= 17'd0; cd2_timer <= 17'd0;
      cd3_timer <= 17'd0; cd4_timer <= 17'd0; cd5_timer <= 17'd0;
      total_count <= 16'd0; ignored_count <= 16'd0; miss_count <= 16'd0;
      exp_x <= 17'sd0; exp_y <= 17'sd0; exp_timer <= 5'd0;
      for (up_i = 0; up_i < 5; up_i = up_i + 1) begin
        t_x[up_i]  <= 17'sd0; t_y[up_i]  <= 17'sd0;
        t_vx[up_i] <= 16'sd0; t_vy[up_i] <= 16'sd0;
      end
      int0_x <= 17'sd0; int0_y <= 17'sd0; int0_vx <= 16'sd0; int0_vy <= 16'sd0;
      int1_x <= 17'sd0; int1_y <= 17'sd0; int1_vx <= 16'sd0; int1_vy <= 16'sd0;
      int2_x <= 17'sd0; int2_y <= 17'sd0; int2_vx <= 16'sd0; int2_vy <= 16'sd0;
      int3_x <= 17'sd0; int3_y <= 17'sd0; int3_vx <= 16'sd0; int3_vy <= 16'sd0;
      int4_x <= 17'sd0; int4_y <= 17'sd0; int4_vx <= 16'sd0; int4_vy <= 16'sd0;
      int5_x <= 17'sd0; int5_y <= 17'sd0; int5_vx <= 16'sd0; int5_vy <= 16'sd0;
    end else begin
      if (ack) begin hit <= 1'b0; miss <= 1'b0; end
      
      // Cooldown timers decrement independently per turret
      if (cd0_timer != 17'd0) cd0_timer <= cd0_timer - 17'd1;
      if (cd1_timer != 17'd0) cd1_timer <= cd1_timer - 17'd1;
      if (cd2_timer != 17'd0) cd2_timer <= cd2_timer - 17'd1;
      if (cd3_timer != 17'd0) cd3_timer <= cd3_timer - 17'd1;
      if (cd4_timer != 17'd0) cd4_timer <= cd4_timer - 17'd1;
      if (cd5_timer != 17'd0) cd5_timer <= cd5_timer - 17'd1;

      // Physics update only happens once per frame (60 Hz)
      if (frame_tick) begin
        frame_cnt <= frame_cnt + 16'd1;
        if (exp_timer != 5'd0) exp_timer <= exp_timer - 5'd1;

        if (t_act == 5'b00000) begin
          // Wave complete: spawn new threats
          if (sw[15]) begin
            // Multi-Threat Raid Mode (V10): 1 to 5 threats simultaneously
            case (lfsr[2:0])
              3'd0: begin
                t_act       <= 5'b00001;
                total_count <= total_count + 16'd1;
              end
              3'd1: begin
                t_act       <= 5'b00011;
                total_count <= total_count + 16'd2;
              end
              3'd2: begin
                t_act       <= 5'b00111;
                total_count <= total_count + 16'd3;
              end
              3'd3: begin
                t_act       <= 5'b01111;
                total_count <= total_count + 16'd4;
              end
              default: begin
                t_act       <= 5'b11111;
                total_count <= total_count + 16'd5;
              end
            endcase
          end else begin
            // Single Threat Baseline
            t_act       <= 5'b00001;
            total_count <= total_count + 16'd1;
          end
          t_x[0]  <= sp0_x;  t_y[0]  <= sp0_y;  t_vx[0]  <= sp0_vx;  t_vy[0]  <= sp0_vy;
          t_x[1]  <= sp1_x;  t_y[1]  <= sp1_y;  t_vx[1]  <= sp1_vx;  t_vy[1]  <= sp1_vy;
          t_x[2]  <= sp2_x;  t_y[2]  <= sp2_y;  t_vx[2]  <= sp2_vx;  t_vy[2]  <= sp2_vy;
          t_x[3]  <= sp3_x;  t_y[3]  <= sp3_y;  t_vx[3]  <= sp3_vx;  t_vy[3]  <= sp3_vy;
          t_x[4]  <= sp4_x;  t_y[4]  <= sp4_y;  t_vx[4]  <= sp4_vx;  t_vy[4]  <= sp4_vy;
        end else begin
          // Process 5 threats with pipelined collisions
          for (up_i = 0; up_i < 5; up_i = up_i + 1) begin
            if (t_act[up_i]) begin
              if (|r_t_hit[up_i]) begin
                t_act[up_i] <= 1'b0;
                hit         <= 1'b1;
                score       <= score + 16'd1;
                exp_x       <= t_x[up_i];
                exp_y       <= t_y[up_i];
                exp_timer   <= 5'd24;
              end else if (r_dome_breach[up_i] || r_turret_breach[up_i]) begin
                t_act[up_i] <= 1'b0;
                miss        <= 1'b1;
                miss_count  <= miss_count + 16'd1;
              end else if (offscreen(t_nx[up_i][16:6], t_ny[up_i][16:6]) || (t_ny[up_i][16:6] >= 11'sd472)) begin
                t_act[up_i]   <= 1'b0;
                ignored_count <= ignored_count + 16'd1;
              end else begin
                t_x[up_i]  <= t_nx[up_i];
                t_y[up_i]  <= t_ny[up_i];
                t_vy[up_i] <= t_vy[up_i] + GRAVITY;
              end
            end
          end

          // Interceptors hit consumption
          if (r_t_hit[0][0] | r_t_hit[1][0] | r_t_hit[2][0] | r_t_hit[3][0] | r_t_hit[4][0]) int_alive[0] <= 1'b0;
          if (r_t_hit[0][1] | r_t_hit[1][1] | r_t_hit[2][1] | r_t_hit[3][1] | r_t_hit[4][1]) int_alive[1] <= 1'b0;
          if (r_t_hit[0][2] | r_t_hit[1][2] | r_t_hit[2][2] | r_t_hit[3][2] | r_t_hit[4][2]) int_alive[2] <= 1'b0;
          if (r_t_hit[0][3] | r_t_hit[1][3] | r_t_hit[2][3] | r_t_hit[3][3] | r_t_hit[4][3]) int_alive[3] <= 1'b0;
          if (r_t_hit[0][4] | r_t_hit[1][4] | r_t_hit[2][4] | r_t_hit[3][4] | r_t_hit[4][4]) int_alive[4] <= 1'b0;
          if (r_t_hit[0][5] | r_t_hit[1][5] | r_t_hit[2][5] | r_t_hit[3][5] | r_t_hit[4][5]) int_alive[5] <= 1'b0;

          // Process Interceptors with Gravity
          if (int_alive[0] && !(r_t_hit[0][0] | r_t_hit[1][0] | r_t_hit[2][0] | r_t_hit[3][0] | r_t_hit[4][0])) begin
            if (offscreen(int0_nx[16:6], int0_ny[16:6]) || int0_ny[16:6] >= 11'sd472) int_alive[0] <= 1'b0;
            else begin int0_x <= int0_nx; int0_y <= int0_ny; int0_vy <= int0_vy + GRAVITY; end
          end
          if (int_alive[1] && !(r_t_hit[0][1] | r_t_hit[1][1] | r_t_hit[2][1] | r_t_hit[3][1] | r_t_hit[4][1])) begin
            if (offscreen(int1_nx[16:6], int1_ny[16:6]) || int1_ny[16:6] >= 11'sd472) int_alive[1] <= 1'b0;
            else begin int1_x <= int1_nx; int1_y <= int1_ny; int1_vy <= int1_vy + GRAVITY; end
          end
          if (int_alive[2] && !(r_t_hit[0][2] | r_t_hit[1][2] | r_t_hit[2][2] | r_t_hit[3][2] | r_t_hit[4][2])) begin
            if (offscreen(int2_nx[16:6], int2_ny[16:6]) || int2_ny[16:6] >= 11'sd472) int_alive[2] <= 1'b0;
            else begin int2_x <= int2_nx; int2_y <= int2_ny; int2_vy <= int2_vy + GRAVITY; end
          end
          if (int_alive[3] && !(r_t_hit[0][3] | r_t_hit[1][3] | r_t_hit[2][3] | r_t_hit[3][3] | r_t_hit[4][3])) begin
            if (offscreen(int3_nx[16:6], int3_ny[16:6]) || int3_ny[16:6] >= 11'sd472) int_alive[3] <= 1'b0;
            else begin int3_x <= int3_nx; int3_y <= int3_ny; int3_vy <= int3_vy + GRAVITY; end
          end
          if (int_alive[4] && !(r_t_hit[0][4] | r_t_hit[1][4] | r_t_hit[2][4] | r_t_hit[3][4] | r_t_hit[4][4])) begin
            if (offscreen(int4_nx[16:6], int4_ny[16:6]) || int4_ny[16:6] >= 11'sd472) int_alive[4] <= 1'b0;
            else begin int4_x <= int4_nx; int4_y <= int4_ny; int4_vy <= int4_vy + GRAVITY; end
          end
          if (int_alive[5] && !(r_t_hit[0][5] | r_t_hit[1][5] | r_t_hit[2][5] | r_t_hit[3][5] | r_t_hit[4][5])) begin
            if (offscreen(int5_nx[16:6], int5_ny[16:6]) || int5_ny[16:6] >= 11'sd472) int_alive[5] <= 1'b0;
            else begin int5_x <= int5_nx; int5_y <= int5_ny; int5_vy <= int5_vy + GRAVITY; end
          end
        end
      end

      // Launch control per turret: checks SW enable, in-flight state, and cooldown
      if (launch) begin
        case (turret_sel)
          3'd0: if (sw[0] && !int_alive[0] && !cooldown_active[0]) begin
                  int_alive[0] <= 1'b1; int0_x <= POS_T0_X; int0_y <= POS_BASE_Y;
                  int0_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int0_vy <= cmd_vy; cd0_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          3'd1: if (sw[1] && !int_alive[1] && !cooldown_active[1]) begin
                  int_alive[1] <= 1'b1; int1_x <= POS_T1_X; int1_y <= POS_BASE_Y;
                  int1_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int1_vy <= cmd_vy; cd1_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          3'd2: if (sw[2] && !int_alive[2] && !cooldown_active[2]) begin
                  int_alive[2] <= 1'b1; int2_x <= POS_T2_X; int2_y <= POS_BASE_Y;
                  int2_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int2_vy <= cmd_vy; cd2_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          3'd3: if (sw[3] && !int_alive[3] && !cooldown_active[3]) begin
                  int_alive[3] <= 1'b1; int3_x <= POS_T3_X; int3_y <= POS_BASE_Y;
                  int3_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int3_vy <= cmd_vy; cd3_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          3'd4: if (sw[4] && !int_alive[4] && !cooldown_active[4]) begin
                  int_alive[4] <= 1'b1; int4_x <= POS_T4_X; int4_y <= POS_BASE_Y;
                  int4_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int4_vy <= cmd_vy; cd4_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          3'd5: if (sw[5] && !int_alive[5] && !cooldown_active[5]) begin
                  int_alive[5] <= 1'b1; int5_x <= POS_T5_X; int5_y <= POS_BASE_Y;
                  int5_vx <= (cmd_vx > 16'sd384) ? 16'sd384 : (cmd_vx < -16'sd384) ? -16'sd384 : cmd_vx;
                  int5_vy <= cmd_vy; cd5_timer <= `TURRET_COOLDOWN_CYCLES;
                end
          default: ;
        endcase
      end
    end
  end
endmodule
