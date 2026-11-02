`timescale 1ns/1ps

// =============================================================================
// Module: cordic_engine
// Purpose: Dedicated 16-iteration hardware vector normalization and CORDIC
//          (Coordinate Rotation Digital Computer) angle engine that computes
//          Euclidean distance, true elevation angle, and rendezvous launch
//          velocity components (cmd_vx, cmd_vy) in 18 clock cycles.
//
// Mathematical Model:
// 1. Vector Displacement:
//      dX = target_x - turret_x
//      dY = target_y - turret_y  (where ground turret Y = 464 << 6 = 29696)
// 2. Relative Rendezvous Trajectory (identical gravity cancels):
//      cmd_vx = thr_vx + (dX / tau)
//      cmd_vy = thr_vy + (dY / tau)
//      Clamped to hardware limit: |cmd_vx| <= 384 (+-6 px/frame)
// 3. CORDIC Vectoring Core (16 iterations using only shifts and additions):
//      Iteratively rotates vector until Y -> 0.
//      z accumulates elevation angle: theta = atan2(|dY|, |dX|).
//      x converges to K * sqrt(dX^2 + dY^2) where K ~= 1.64676.
//      Distance unscaled by 1/K ~= 0.60725 ~= 622/1024.
//
// Latency:
// - Cycle 0: Setup, displacement computation, quadrant detection
// - Cycles 1..16: 16-step shift-add CORDIC vectoring iterations
// - Cycle 17: Velocity division, magnitude unscaling, and clamp
// - Cycle 18: Latch outputs and assert done pulse (18 clock cycles total)
// =============================================================================

module cordic_engine #(
  parameter signed [15:0] MAX_VX = 16'sd384 // Hardware velocity clamp (+-6 px/frame)
)(
  input wire        clk,
  input wire        rst,
  input wire        start,

  // Target and turret coordinate inputs (Q10.6)
  input wire signed [16:0] target_x,
  input wire signed [16:0] target_y,
  input wire signed [16:0] turret_x,
  input wire signed [16:0] turret_y,

  // Target flight time and threat velocity
  input wire [15:0]        tau,
  input wire signed [15:0] thr_vx,
  input wire signed [15:0] thr_vy,

  // Computation status and outputs
  output reg        busy,
  output reg        done,
  output reg signed [15:0] cmd_vx,
  output reg signed [15:0] cmd_vy,
  output reg [16:0]        distance, // Euclidean distance in pixels
  output reg [15:0]        angle     // Elevation angle (8192 = 45 deg, 16384 = 90 deg)
);

  localparam IDLE  = 2'd0;
  localparam SETUP = 2'd1;
  localparam ITER  = 2'd2;
  localparam SOLVE = 2'd3;

  reg [1:0] state;
  reg [3:0] iter_count;

  // Registered inputs
  reg signed [31:0] r_dx;
  reg signed [31:0] r_dy;
  reg [15:0]        r_tau;
  reg signed [15:0] r_tvx;
  reg signed [15:0] r_tvy;

  // CORDIC iteration registers (signed 32-bit fixed point)
  reg signed [31:0] x_val;
  reg signed [31:0] y_val;
  reg [31:0]        z_val;

  // CORDIC Arctangent Lookup Table: atan(2^-i) scaled to 2^16 = 360 degrees
  // 8192 = 45.0 degrees, 4836 = 26.565 deg, etc.
  reg [15:0] atan_lut [0:15];
  initial begin
    atan_lut[0]  = 16'd8192; // 45.000 deg
    atan_lut[1]  = 16'd4836; // 26.565 deg
    atan_lut[2]  = 16'd2555; // 14.036 deg
    atan_lut[3]  = 16'd1297; //  7.125 deg
    atan_lut[4]  = 16'd651;  //  3.576 deg
    atan_lut[5]  = 16'd326;  //  1.790 deg
    atan_lut[6]  = 16'd163;  //  0.895 deg
    atan_lut[7]  = 16'd81;   //  0.448 deg
    atan_lut[8]  = 16'd41;   //  0.224 deg
    atan_lut[9]  = 16'd20;   //  0.112 deg
    atan_lut[10] = 16'd10;   //  0.056 deg
    atan_lut[11] = 16'd5;    //  0.028 deg
    atan_lut[12] = 16'd3;    //  0.014 deg
    atan_lut[13] = 16'd1;    //  0.007 deg
    atan_lut[14] = 16'd1;    //  0.003 deg
    atan_lut[15] = 16'd0;    //  0.002 deg
  end

  // Shifted values for CORDIC step
  wire signed [31:0] x_shift = x_val >>> iter_count;
  wire signed [31:0] y_shift = y_val >>> iter_count;

  // Computation temporaries
  reg signed [31:0] vx_calc;
  reg signed [31:0] vy_calc;
  reg [31:0]        unscaled_mag;

  // 16-cycle restoring bit-serial divider registers for relative velocity (dx/tau, dy/tau)
  reg [15:0] div_x_quo, div_x_rem;
  reg [15:0] div_y_quo, div_y_rem;
  wire [16:0] trial_x = {div_x_rem[14:0], div_x_quo[15]} - {1'b0, r_tau};
  wire [16:0] trial_y = {div_y_rem[14:0], div_y_quo[15]} - {1'b0, r_tau};
  wire signed [31:0] q_x = (r_dx < 0) ? -$signed({16'd0, div_x_quo}) : $signed({16'd0, div_x_quo});
  wire signed [31:0] q_y = (r_dy < 0) ? -$signed({16'd0, div_y_quo}) : $signed({16'd0, div_y_quo});

  always @(posedge clk) begin
    if (rst) begin
      state        <= IDLE;
      busy         <= 1'b0;
      done         <= 1'b0;
      iter_count   <= 4'd0;
      cmd_vx       <= 16'sd0;
      cmd_vy       <= 16'sd0;
      distance     <= 17'd0;
      angle        <= 16'd0;
      r_dx         <= 32'sd0;
      r_dy         <= 32'sd0;
      r_tau        <= 16'd0;
      r_tvx        <= 16'sd0;
      r_tvy        <= 16'sd0;
      x_val        <= 32'sd0;
      y_val        <= 32'sd0;
      z_val        <= 32'd0;
    end else begin
      done <= 1'b0; // Default pulse

      case (state)
        IDLE: begin
          busy <= 1'b0;
          if (start) begin
            busy       <= 1'b1;
            r_dx       <= $signed({{15{target_x[16]}}, target_x}) - $signed({{15{turret_x[16]}}, turret_x});
            r_dy       <= $signed({{15{target_y[16]}}, target_y}) - $signed({{15{turret_y[16]}}, turret_y});
            r_tau      <= (tau > 16'd0) ? tau : 16'd1;
            r_tvx      <= thr_vx;
            r_tvy      <= thr_vy;
            state      <= SETUP;
          end
        end

        SETUP: begin
          // Initialize CORDIC registers with absolute displacements |dX|, |dY|
          // to vector in First Quadrant (0 to 90 degrees)
          x_val      <= (r_dx < 0) ? -r_dx : r_dx;
          y_val      <= (r_dy < 0) ? -r_dy : r_dy;
          z_val      <= 32'd0;
          iter_count <= 4'd0;

          // Initialize parallel bit-serial dividers
          div_x_quo  <= (r_dx < 0) ? -r_dx[15:0] : r_dx[15:0];
          div_x_rem  <= 16'd0;
          div_y_quo  <= (r_dy < 0) ? -r_dy[15:0] : r_dy[15:0];
          div_y_rem  <= 16'd0;
          state      <= ITER;
        end

        ITER: begin
          // Shift-Add CORDIC vectoring step: rotate towards Y = 0
          if (y_val > 0) begin
            x_val <= x_val + y_shift;
            y_val <= y_val - x_shift;
            z_val <= z_val + {16'd0, atan_lut[iter_count]};
          end else begin
            x_val <= x_val - y_shift;
            y_val <= y_val + x_shift;
            z_val <= z_val - {16'd0, atan_lut[iter_count]};
          end

          // Parallel 1-bit per cycle restoring division for dx/tau and dy/tau
          if (!trial_x[16]) begin
            div_x_rem <= trial_x[15:0];
            div_x_quo <= {div_x_quo[14:0], 1'b1};
          end else begin
            div_x_rem <= {div_x_rem[14:0], div_x_quo[15]};
            div_x_quo <= {div_x_quo[14:0], 1'b0};
          end

          if (!trial_y[16]) begin
            div_y_rem <= trial_y[15:0];
            div_y_quo <= {div_y_quo[14:0], 1'b1};
          end else begin
            div_y_rem <= {div_y_rem[14:0], div_y_quo[15]};
            div_y_quo <= {div_y_quo[14:0], 1'b0};
          end

          iter_count <= iter_count + 4'd1;
          if (iter_count == 4'd15) begin
            state <= SOLVE;
          end
        end

        SOLVE: begin
          // 1. Magnitude calculation: unscale by 1/K ~= 622/1024
          unscaled_mag = (x_val * 32'd622) >> 10;
          distance     <= unscaled_mag[22:6]; // Convert Q10.6 to integer pixels

          // 2. Elevation angle
          angle        <= z_val[15:0];

          // 3. Relative rendezvous velocity (computed via parallel bit-serial divider):
          //    cmd_vx = thr_vx + (dX / tau)
          //    cmd_vy = thr_vy + (dY / tau)
          vx_calc = $signed({{16{r_tvx[15]}}, r_tvx}) + q_x;
          vy_calc = $signed({{16{r_tvy[15]}}, r_tvy}) + q_y;

          // 4. Hardware velocity clamp: |cmd_vx| <= MAX_VX (384 = +-6 px/frame)
          if (vx_calc > $signed({{16{MAX_VX[15]}}, MAX_VX}))
            cmd_vx <= MAX_VX;
          else if (vx_calc < -$signed({{16{MAX_VX[15]}}, MAX_VX}))
            cmd_vx <= -MAX_VX;
          else
            cmd_vx <= vx_calc[15:0];

          cmd_vy <= vy_calc[15:0];

          busy   <= 1'b0;
          done   <= 1'b1;
          state  <= IDLE;
        end

        default: state <= IDLE;
      endcase
    end
  end

endmodule

