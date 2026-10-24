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

  // Interceptor missile velocity clamping (+-6 px/frame = +-384 Q10.6):
  localparam signed [15:0] VEL_CLAMP_MAX = 16'sd384;
  localparam signed [15:0] VEL_CLAMP_MIN = -16'sd384;

  // Multi-threat trajectory coordinate scaling and launch pacing parameters:
  localparam MAX_THREAT_FLIGHT_TIME = 16'd600; // Cap threat flight envelope (10 seconds @ 60Hz)
  wire [15:0] threat_altitude = thr_y[16:6];   // Integer altitude for proximity evaluation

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
// --- HIT DETECTION (Combinational for all 6 active interceptors) ---
  wire signed [10:0] tpx  = thr_x[16:6],  tpy  = thr_y[16:6];
  wire signed [11:0] dx0 = tpx - int0_x[16:6], dy0 = tpy - int0_y[16:6];
  wire signed [11:0] dx1 = tpx - int1_x[16:6], dy1 = tpy - int1_y[16:6];
  wire signed [11:0] dx2 = tpx - int2_x[16:6], dy2 = tpy - int2_y[16:6];
  wire signed [11:0] dx3 = tpx - int3_x[16:6], dy3 = tpy - int3_y[16:6];
  wire signed [11:0] dx4 = tpx - int4_x[16:6], dy4 = tpy - int4_y[16:6];
  wire signed [11:0] dx5 = tpx - int5_x[16:6], dy5 = tpy - int5_y[16:6];

  wire ov0 = int_alive[0] && (dx0 > -12'sd12 && dx0 < 12'sd12) && (dy0 > -12'sd12 && dy0 < 12'sd12);
  wire ov1 = int_alive[1] && (dx1 > -12'sd12 && dx1 < 12'sd12) && (dy1 > -12'sd12 && dy1 < 12'sd12);
  wire ov2 = int_alive[2] && (dx2 > -12'sd12 && dx2 < 12'sd12) && (dy2 > -12'sd12 && dy2 < 12'sd12);
  wire ov3 = int_alive[3] && (dx3 > -12'sd12 && dx3 < 12'sd12) && (dy3 > -12'sd12 && dy3 < 12'sd12);
  wire ov4 = int_alive[4] && (dx4 > -12'sd12 && dx4 < 12'sd12) && (dy4 > -12'sd12 && dy4 < 12'sd12);
  wire ov5 = int_alive[5] && (dx5 > -12'sd12 && dx5 < 12'sd12) && (dy5 > -12'sd12 && dy5 < 12'sd12);
  wire any_overlap = ov0 | ov1 | ov2 | ov3 | ov4 | ov5;

  // --- DOME BREACH DETECTION (Width 460 px: 90 to 550, Height 220 px) ---
  wire [10:0] u_dx = (tpx > 11'sd320) ? (tpx - 11'sd320) : (11'sd320 - tpx);
  wire [10:0] u_dy = (tpy > 11'sd472) ? (tpy - 11'sd472) : (11'sd472 - tpy);
  wire [12:0] term_x = u_dx * 13'd22;
  wire [12:0] term_y = u_dy * 13'd23;
  wire [25:0] ellipse_metric = (term_x * term_x) + (term_y * term_y);
  wire dome_breach = thr_alive && (u_dy <= 11'd220) && (ellipse_metric <= 26'd25603600);

  // --- 6 TURRETS SELF-DEFENSE SAFETY PERIMETERS (+-20 px per turret) ---
  wire hit_t0 = (tpx >= 11'sd25  && tpx <= 11'sd65);
  wire hit_t1 = (tpx >= 11'sd100 && tpx <= 11'sd140);
  wire hit_t2 = (tpx >= 11'sd140 && tpx <= 11'sd180);
  wire hit_t3 = (tpx >= 11'sd460 && tpx <= 11'sd500);
  wire hit_t4 = (tpx >= 11'sd530 && tpx <= 11'sd570);
  wire hit_t5 = (tpx >= 11'sd575 && tpx <= 11'sd615);
  // --- NEXT POSITION CALCULATION ---
  
  // Clean declaration ordering for trajectory and breach signals:
  // wire signed [16:0] thr_nx = thr_x + {thr_vx[15], thr_vx};
  // wire signed [16:0] thr_ny = thr_y + {thr_vy[15], thr_vy};
  
  wire signed [16:0] thr_nx  = thr_x  + {thr_vx[15],  thr_vx};
  wire signed [16:0] thr_ny  = thr_y  + {thr_vy[15],  thr_vy};

  wire any_hit_turret = hit_t0 | hit_t1 | hit_t2 | hit_t3 | hit_t4 | hit_t5;
  wire turret_breach  = thr_alive && any_hit_turret && (thr_ny[16:6] >= 11'sd456);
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

  function offscreen;
    input signed [10:0] px, py;
    offscreen = (px < 11'sd0) || (px > 11'sd639) || (py < 11'sd0);
  endfunction
  
  // --- ATTACKER TACTICAL THREAT GENERATOR (Aggressive Attacks on [90, 550]) ---
  reg [9:0]         spawn_px;
  reg signed [15:0] gen_vx;
  wire signed [15:0] gen_vy = 16'sd180 + {8'd0, lfsr[28:21]};

  always @* begin
    case (lfsr[31:28])
      4'h0, 4'h1, 4'h2, 4'h3: begin
        spawn_px = 10'd240 + {2'b0, lfsr[6:0]} + {5'd0, lfsr[11:8]};
        gen_vx   = {{7{lfsr[18]}}, lfsr[18:11], 1'b0};
      end
      4'h4, 4'h5, 4'h6, 4'h7: begin
        spawn_px = 10'd120 + {2'b0, lfsr[6:0]};
        gen_vx   = 16'sd48 + {8'd0, lfsr[17:11]};
      end
      4'h8, 4'h9, 4'hA, 4'hB: begin
        spawn_px = 10'd390 + {2'b0, lfsr[6:0]};
        gen_vx   = -16'sd48 - {8'd0, lfsr[17:11]};
      end
      4'hC: begin
        spawn_px = 10'd105 + {5'd0, lfsr[4:0]};
        gen_vx   = {{10{lfsr[17]}}, lfsr[17:12]};
      end
      4'hD: begin
        spawn_px = 10'd505 + {5'd0, lfsr[4:0]};
        gen_vx   = {{10{lfsr[17]}}, lfsr[17:12]};
      end
      4'hE: begin
        spawn_px = 10'd30 + {5'd0, lfsr[4:0]};
        gen_vx   = -16'sd128;
      end
      default: begin
        spawn_px = 10'd560 + {5'd0, lfsr[4:0]};
        gen_vx   = 16'sd128;
      end
    endcase
  end

  always @(posedge clk) begin
    if (rst) begin
      thr_alive <= 1'b0; int_alive <= 6'b0;
      hit <= 1'b0; miss <= 1'b0;
      score <= 16'd0; frame_cnt <= 16'd0;
      cd0_timer <= 17'd0; cd1_timer <= 17'd0; cd2_timer <= 17'd0;
      cd3_timer <= 17'd0; cd4_timer <= 17'd0; cd5_timer <= 17'd0;
      total_count <= 16'd0; ignored_count <= 16'd0; miss_count <= 16'd0;
      thr_x <= 17'sd0; thr_y <= 17'sd0; thr_vx <= 16'sd0; thr_vy <= 16'sd0;
      int0_x <= 17'sd0; int0_y <= 17'sd0; int0_vx <= 16'sd0; int0_vy <= 16'sd0;
      int1_x <= 17'sd0; int1_y <= 17'sd0; int1_vx <= 16'sd0; int1_vy <= 16'sd0;
      int2_x <= 17'sd0; int2_y <= 17'sd0; int2_vx <= 16'sd0; int2_vy <= 16'sd0;
      int3_x <= 17'sd0; int3_y <= 17'sd0; int3_vx <= 16'sd0; int3_vy <= 16'sd0;
      int4_x <= 17'sd0; int4_y <= 17'sd0; int4_vx <= 16'sd0; int4_vy <= 16'sd0;
      int5_x <= 17'sd0; int5_y <= 17'sd0; int5_vx <= 16'sd0; int5_vy <= 16'sd0;
    end else begin
    // Collision handshake protocol: asserting MMIO 'ack' clears latched hit/miss flags.
    // if (ack) begin hit <= 1'b0; miss <= 1'b0; end
    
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
        
        // Handle Collisions First
        if (thr_alive && any_overlap) begin
          hit <= 1'b1; score <= score + 16'd1;
          thr_alive <= 1'b0;
          if (ov0) int_alive[0] <= 1'b0;
          if (ov1) int_alive[1] <= 1'b0;
          if (ov2) int_alive[2] <= 1'b0;
          if (ov3) int_alive[3] <= 1'b0;
          if (ov4) int_alive[4] <= 1'b0;
          if (ov5) int_alive[5] <= 1'b0;
        end else begin
          
          // Process Threat State
          if (!thr_alive) begin
            thr_x       <= {1'b0, spawn_px, 6'd0};
            thr_y       <= 17'sd0;
            thr_vx      <= gen_vx;
            thr_vy      <= gen_vy;
            thr_alive   <= 1'b1;
            total_count <= total_count + 16'd1;
          end else if (dome_breach || turret_breach) begin
            thr_alive  <= 1'b0; 
            miss       <= 1'b1;
            miss_count <= miss_count + 16'd1;      
          end else if (offscreen(thr_nx[16:6], thr_ny[16:6]) || thr_ny[16:6] >= 11'sd472) begin
            thr_alive     <= 1'b0; 
            miss          <= 1'b0;      
            ignored_count <= ignored_count + 16'd1;
          end else begin
            thr_x  <= thr_nx;
            thr_y  <= thr_ny;
            thr_vy <= thr_vy + GRAVITY;
          end
          
          // Process Interceptors with Gravity
          if (int_alive[0]) begin
            if (offscreen(int0_nx[16:6], int0_ny[16:6]) || int0_ny[16:6] >= 11'sd472) int_alive[0] <= 1'b0;
            else begin int0_x <= int0_nx; int0_y <= int0_ny; int0_vy <= int0_vy + GRAVITY; end
          end
          if (int_alive[1]) begin
            if (offscreen(int1_nx[16:6], int1_ny[16:6]) || int1_ny[16:6] >= 11'sd472) int_alive[1] <= 1'b0;
            else begin int1_x <= int1_nx; int1_y <= int1_ny; int1_vy <= int1_vy + GRAVITY; end
          end
          if (int_alive[2]) begin
            if (offscreen(int2_nx[16:6], int2_ny[16:6]) || int2_ny[16:6] >= 11'sd472) int_alive[2] <= 1'b0;
            else begin int2_x <= int2_nx; int2_y <= int2_ny; int2_vy <= int2_vy + GRAVITY; end
          end
          if (int_alive[3]) begin
            if (offscreen(int3_nx[16:6], int3_ny[16:6]) || int3_ny[16:6] >= 11'sd472) int_alive[3] <= 1'b0;
            else begin int3_x <= int3_nx; int3_y <= int3_ny; int3_vy <= int3_vy + GRAVITY; end
          end
          if (int_alive[4]) begin
            if (offscreen(int4_nx[16:6], int4_ny[16:6]) || int4_ny[16:6] >= 11'sd472) int_alive[4] <= 1'b0;
            else begin int4_x <= int4_nx; int4_y <= int4_ny; int4_vy <= int4_vy + GRAVITY; end
          end
          if (int_alive[5]) begin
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