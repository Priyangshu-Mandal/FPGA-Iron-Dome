`timescale 1ns/1ps

// =============================================================================
// Module: particle_engine
// Purpose: Dedicated pure-hardware multi-particle generator for Project Iron Dome.
//          Simulates real-time rocket smoke trails, radial explosion shrapnel,
//          and burning debris particles entirely within FPGA logic fabric.
//
// Architectural Details:
// - 32 independent hardware particle slots:
//     - Slots [15:0] : Interception fireball & radial shrapnel debris.
//     - Slots [31:16]: Trailing missile smoke puffs with expanding dispersion.
// - 60 Hz Kinematic Integration (synchronized to frame_tick):
//     - Updates position: X += Vx, Y += Vy
//     - Applies gravity to heavy shrapnel: Vy += 1
//     - Lifetime decay: life -= 1 (particles automatically expire when life == 0)
// - Beam-Racing Combinational Renderer:
//     - Evaluates spatial overlap between VGA raster beam (hc, vc) and particles.
//     - Color heat gradient based on 4-bit lifetime:
//         Life 13..15: White-Yellow Blast Core (12'hFFE)
//         Life 10..12: Intense Golden Yellow (12'hFE2)
//         Life  7..9 : Fiery Orange Flare (12'hF70)
//         Life  4..6 : Deep Red Embers (12'hC31)
//         Life  1..3 : Dissipating Gray Smoke (12'h555)
// - Zero CPU Overhead: Runs autonomously at 100 MHz clock rate.
// =============================================================================

module particle_engine #(
  parameter NUM_EXPLOSION = 16,
  parameter NUM_SMOKE     = 16,
  parameter TOTAL_PARTS   = 32
)(
  input wire        clk,
  input wire        rst,
  input wire        frame_tick,    // 60 Hz frame synchronization pulse

  // Event strobes from physics engine (rtl/obj_engine.v)
  input wire        hit,           // Mid-air interception hit pulse
  input wire        miss,          // Ground / dome breach impact pulse
  input wire signed [16:0] hit_x,  // Collision coordinate X (Q10.6)
  input wire signed [16:0] hit_y,  // Collision coordinate Y (Q10.6)

  // Missile positions for smoke trail generation
  input wire signed [16:0] thr_x, thr_y,
  input wire        thr_alive,
  input wire signed [16:0] int0_x, int0_y,
  input wire signed [16:0] int1_x, int1_y,
  input wire signed [16:0] int2_x, int2_y,
  input wire signed [16:0] int3_x, int3_y,
  input wire signed [16:0] int4_x, int4_y,
  input wire signed [16:0] int5_x, int5_y,
  input wire [5:0]  int_alive,

  // Pseudo-random vector entropy from Galois LFSR
  input wire [31:0] lfsr,

  // VGA raster beam coordinates from vga_timing.v
  input wire [9:0]  hc,
  input wire [9:0]  vc,

  // Direct video output signals to renderer
  output reg        particle_on,
  output reg [11:0] particle_color
);

  // ---------------------------------------------------------------------------
  // Particle Storage Registers (32 hardware slots)
  // ---------------------------------------------------------------------------
  reg [9:0]         p_x    [0:TOTAL_PARTS-1]; // Integer pixel X (0..639)
  reg [9:0]         p_y    [0:TOTAL_PARTS-1]; // Integer pixel Y (0..479)
  reg signed [4:0]  p_vx   [0:TOTAL_PARTS-1]; // Velocity X (-16..+15 px/frame)
  reg signed [4:0]  p_vy   [0:TOTAL_PARTS-1]; // Velocity Y (-16..+15 px/frame)
  reg [3:0]         p_life [0:TOTAL_PARTS-1]; // 4-bit lifetime decay counter (0 = dead)
  reg               p_is_shrapnel [0:TOTAL_PARTS-1]; // 1 = shrapnel, 0 = smoke

  // Smoke spawn round-robin pointer
  reg [3:0] smoke_ptr;

  // Frame divider for smoke generation (spawn every 2 frames)
  reg [1:0] smoke_div;

  // Smoke position helpers
  reg [9:0] ix, iy;

  integer i;

  // Radial velocities table for 16-way radial explosion burst
  wire signed [4:0] burst_vx [0:15];
  wire signed [4:0] burst_vy [0:15];
  assign burst_vx[0]  =  5'sd4; assign burst_vy[0]  =  5'sd0;
  assign burst_vx[1]  =  5'sd4; assign burst_vy[1]  =  5'sd2;
  assign burst_vx[2]  =  5'sd3; assign burst_vy[2]  =  5'sd3;
  assign burst_vx[3]  =  5'sd2; assign burst_vy[3]  =  5'sd4;
  assign burst_vx[4]  =  5'sd0; assign burst_vy[4]  =  5'sd4;
  assign burst_vx[5]  = -5'sd2; assign burst_vy[5]  =  5'sd4;
  assign burst_vx[6]  = -5'sd3; assign burst_vy[6]  =  5'sd3;
  assign burst_vx[7]  = -5'sd4; assign burst_vy[7]  =  5'sd2;
  assign burst_vx[8]  = -5'sd4; assign burst_vy[8]  =  5'sd0;
  assign burst_vx[9]  = -5'sd4; assign burst_vy[9]  = -5'sd2;
  assign burst_vx[10] = -5'sd3; assign burst_vy[10] = -5'sd3;
  assign burst_vx[11] = -5'sd2; assign burst_vy[11] = -5'sd4;
  assign burst_vx[12] =  5'sd0; assign burst_vy[12] = -5'sd4;
  assign burst_vx[13] =  5'sd2; assign burst_vy[13] = -5'sd4;
  assign burst_vx[14] =  5'sd3; assign burst_vy[14] = -5'sd3;
  assign burst_vx[15] =  5'sd4; assign burst_vy[15] = -5'sd2;

  // ---------------------------------------------------------------------------
  // Synchronous State Machine: Particle Kinematics & Lifetime Management
  // ---------------------------------------------------------------------------
  always @(posedge clk) begin
    if (rst) begin
      smoke_ptr <= 4'd0;
      smoke_div <= 2'd0;
      for (i = 0; i < TOTAL_PARTS; i = i + 1) begin
        p_x[i]           <= 10'd0;
        p_y[i]           <= 10'd0;
        p_vx[i]          <= 5'sd0;
        p_vy[i]          <= 5'sd0;
        p_life[i]        <= 4'd0;
        p_is_shrapnel[i] <= 1'b0;
      end
    end else begin
      // --- 1. EXPLOSION BURST TRIGGER (Instantaneous on hit or miss) ---
      if (hit || miss) begin
        for (i = 0; i < NUM_EXPLOSION; i = i + 1) begin
          p_x[i]           <= hit_x[15:6] + {8'd0, lfsr[i +: 2]}; // Jitter origin
          p_y[i]           <= hit_y[15:6] + {8'd0, lfsr[i+8 +: 2]};
          p_vx[i]          <= burst_vx[i] + $signed({{3{lfsr[i+8]}}, lfsr[i+4 +: 2]});
          p_vy[i]          <= burst_vy[i] + $signed({{3{lfsr[i+16]}}, lfsr[i+12 +: 2]});
          p_life[i]        <= 4'd15; // Max 15-frame fireball lifetime (~250 ms)
          p_is_shrapnel[i] <= 1'b1;
        end
      end

      // --- 2. 60 HZ FRAME UPDATE: Kinematic Integration & Smoke Spawning ---
      if (frame_tick) begin
        smoke_div <= smoke_div + 2'd1;

        // Kinematic integration for all 32 particles
        for (i = 0; i < TOTAL_PARTS; i = i + 1) begin
          if (p_life[i] > 4'd0) begin
            // Position step: pos += vel
            p_x[i] <= p_x[i] + {{5{p_vx[i][4]}}, p_vx[i]};
            p_y[i] <= p_y[i] + {{5{p_vy[i][4]}}, p_vy[i]};

            // Gravity effect on heavy shrapnel debris
            if (p_is_shrapnel[i]) begin
              p_vy[i] <= p_vy[i] + 5'sd1;
            end

            // Lifetime decay
            p_life[i] <= p_life[i] - 4'd1;
          end
        end

        // Spawn smoke behind active interceptors or threat (every 2 frames)
        if (smoke_div == 2'd1) begin
          // Threat missile smoke trail (only when within visible screen bounds)
          if (thr_alive && !thr_x[16] && thr_x[16:6] <= 11'sd639) begin
            p_x[NUM_EXPLOSION + smoke_ptr]           <= thr_x[16:6];
            p_y[NUM_EXPLOSION + smoke_ptr]           <= thr_y[16:6] - 10'd4; // Just behind rocket
            p_vx[NUM_EXPLOSION + smoke_ptr]          <= $signed({{4{lfsr[smoke_ptr]}}, 1'b0});
            p_vy[NUM_EXPLOSION + smoke_ptr]          <= -5'sd1; // Slowly drifts upwards
            p_life[NUM_EXPLOSION + smoke_ptr]        <= 4'd10;
            p_is_shrapnel[NUM_EXPLOSION + smoke_ptr] <= 1'b0;
            smoke_ptr <= smoke_ptr + 4'd1;
          end

          // Active interceptor rocket smoke trail
          if (|int_alive) begin
            if (int_alive[0]) begin ix = int0_x[16:6]; iy = int0_y[16:6]; end
            else if (int_alive[1]) begin ix = int1_x[16:6]; iy = int1_y[16:6]; end
            else if (int_alive[2]) begin ix = int2_x[16:6]; iy = int2_y[16:6]; end
            else if (int_alive[3]) begin ix = int3_x[16:6]; iy = int3_y[16:6]; end
            else if (int_alive[4]) begin ix = int4_x[16:6]; iy = int4_y[16:6]; end
            else                   begin ix = int5_x[16:6]; iy = int5_y[16:6]; end

            p_x[NUM_EXPLOSION + smoke_ptr]           <= ix;
            p_y[NUM_EXPLOSION + smoke_ptr]           <= iy + 10'd4; // Tail flame smoke
            p_vx[NUM_EXPLOSION + smoke_ptr]          <= $signed({{4{lfsr[smoke_ptr+4]}}, 1'b0});
            p_vy[NUM_EXPLOSION + smoke_ptr]          <= 5'sd1;
            p_life[NUM_EXPLOSION + smoke_ptr]        <= 4'd12;
            p_is_shrapnel[NUM_EXPLOSION + smoke_ptr] <= 1'b0;
            smoke_ptr <= smoke_ptr + 4'd1;
          end
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 3. COMBINATIONAL BEAM-RACING RENDERER
  // Evaluates whether current pixel (hc, vc) overlaps any living particle.
  // ---------------------------------------------------------------------------
  wire [TOTAL_PARTS-1:0] p_hit_mask;
  wire [3:0]             p_hit_life [0:TOTAL_PARTS-1];

  genvar g;
  generate
    for (g = 0; g < TOTAL_PARTS; g = g + 1) begin : gen_p_match
      // Distance from beam to particle center
      wire signed [10:0] dx = $signed({1'b0, hc}) - $signed({1'b0, p_x[g]});
      wire signed [10:0] dy = $signed({1'b0, vc}) - $signed({1'b0, p_y[g]});

      // Shrapnel is 2x2 pixels; old smoke disperses up to 4x4 pixels
      wire signed [10:0] rad = (p_is_shrapnel[g] || p_life[g] > 4'd8) ? 11'sd1 : 11'sd2;

      assign p_hit_mask[g] = (p_life[g] > 4'd0) &&
                             (dx >= -rad && dx <= rad) &&
                             (dy >= -rad && dy <= rad);
      assign p_hit_life[g] = p_life[g];
    end
  endgenerate

  // Balanced 3-level tree for fast timing closure (reduces 32 cascading comparisons to 3 levels)
  wire [3:0] active_life [0:31];
  genvar al;
  generate
    for (al = 0; al < 32; al = al + 1) begin : gen_al
      assign active_life[al] = p_hit_mask[al] ? p_hit_life[al] : 4'd0;
    end
  endgenerate

  function [3:0] max4;
    input [3:0] a, b, c, d;
    reg [3:0] m1, m2;
    begin
      m1 = (a > b) ? a : b;
      m2 = (c > d) ? c : d;
      max4 = (m1 > m2) ? m1 : m2;
    end
  endfunction

  wire [3:0] gmax [0:7];
  assign gmax[0] = max4(active_life[0],  active_life[1],  active_life[2],  active_life[3]);
  assign gmax[1] = max4(active_life[4],  active_life[5],  active_life[6],  active_life[7]);
  assign gmax[2] = max4(active_life[8],  active_life[9],  active_life[10], active_life[11]);
  assign gmax[3] = max4(active_life[12], active_life[13], active_life[14], active_life[15]);
  assign gmax[4] = max4(active_life[16], active_life[17], active_life[18], active_life[19]);
  assign gmax[5] = max4(active_life[20], active_life[21], active_life[22], active_life[23]);
  assign gmax[6] = max4(active_life[24], active_life[25], active_life[26], active_life[27]);
  assign gmax[7] = max4(active_life[28], active_life[29], active_life[30], active_life[31]);

  wire [3:0] submax0 = max4(gmax[0], gmax[1], gmax[2], gmax[3]);
  wire [3:0] submax1 = max4(gmax[4], gmax[5], gmax[6], gmax[7]);
  wire [3:0] max_life = (submax0 > submax1) ? submax0 : submax1;

  always @* begin
    particle_on = |p_hit_mask;

    // Thermal color gradient
    if      (max_life >= 4'd12) particle_color = 12'hFFE; // Intense White-Yellow Blast Core
    else if (max_life >= 4'd8)  particle_color = 12'hFE2; // Bright Golden Fire
    else if (max_life >= 4'd5)  particle_color = 12'hF70; // Vivid Orange Shrapnel
    else if (max_life >= 4'd2)  particle_color = 12'hB21; // Burning Red Embers
    else                        particle_color = 12'h667; // Soft Dissipating Gray Smoke
  end

endmodule
