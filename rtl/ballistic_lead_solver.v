`timescale 1ns/1ps

// =============================================================================
// Module: ballistic_lead_solver
// Purpose: Dedicated hardware accelerator computing ballistic missile trajectory
//          forward-prediction and ground-impact coordinates in 18 clock cycles.
//
// Physics Model (matching rtl/obj_engine.v and sw/iron_dome_player.s):
// - Positions and velocities represented in Q10.6 fixed-point (64 units = 1 pixel).
// - Gravity acceleration: g = 4 (0.0625 px/frame^2 in Q10.6).
// - Ground impact plane: GROUND_Y = 472 px = 30208 in Q10.6.
// - Discrete physics equations:
//     y(tau) = y0 + vy * tau + 2 * tau * (tau - 1)
//            = 2*tau^2 + (vy - 2)*tau + y0
// - Target ground condition: y(tau) = GROUND_Y
//     2*tau^2 + (vy - 2)*tau - (GROUND_Y - y0) = 0
// - Quadratic solution:
//     a = 2, b = vy - 2, c = -(GROUND_Y - y0) = -delta_y
//     Discriminant D = b^2 - 4*a*c = (vy - 2)^2 + 8 * delta_y
//     tau = (-b + sqrt(D)) / (2*a) = (-(vy - 2) + sqrt(D)) >>> 2
// - Horizontal ground impact:
//     x_impact = x0 + vx * tau
// - Threat classification:
//     Dome protected zone: x_impact in [DOME_X_MIN, DOME_X_MAX]
//     is_threat = (x_impact >= 5760 && x_impact <= 35200)
//
// Latency:
// - Cycle 0: Setup, discriminant D computation
// - Cycles 1..16: 16-step non-restoring integer square root pipeline
// - Cycle 17: Solve tau and calculate x_impact
// - Cycle 18: Latch final outputs and assert done pulse (18 clock cycles total)
// =============================================================================

module ballistic_lead_solver #(
  parameter signed [16:0] GROUND_Y   = 17'sd30208, // 472 << 6
  parameter signed [16:0] DOME_X_MIN = 17'sd960,   //  15 << 6 (covers Turret 0 perimeter + flank drift)
  parameter signed [16:0] DOME_X_MAX = 17'sd40000  // 625 << 6 (covers Turret 5 perimeter + flank drift)
)(
  input wire        clk,
  input wire        rst,
  input wire        start,

  // Threat snapshot inputs (Q10.6 fixed-point)
  input wire signed [16:0] thr_x,
  input wire signed [16:0] thr_y,
  input wire signed [15:0] thr_vx,
  input wire signed [15:0] thr_vy,

  // Computation status and outputs
  output reg        busy,
  output reg        done,
  output reg signed [16:0] x_impact,
  output reg [15:0]        tau_impact,
  output reg               is_threat
);

  // Internal state machine definitions
  localparam IDLE   = 3'd0;
  localparam SETUP  = 3'd1;
  localparam SQRT   = 3'd2;
  localparam SOLVE  = 3'd3;
  localparam FINISH = 3'd4;

  reg [2:0] state;
  reg [4:0] sqrt_step;

  // Registered input operands
  reg signed [16:0] r_x0;
  reg signed [16:0] r_y0;
  reg signed [15:0] r_vx;
  reg signed [15:0] r_vy;

  // Quadratic intermediate values
  reg signed [31:0] r_b;        // (vy - 2)
  reg signed [31:0] r_delta_y;  // (GROUND_Y - y0)
  reg [31:0]        r_radicand; // D = b^2 + 8*delta_y

  // Integer non-restoring square root datapath registers
  reg [31:0] rem;
  reg [15:0] root;
  wire [31:0] rem_cand;

  // Next candidate remainder in non-restoring bit-pair step
  wire [31:0] trial_sub = {rem[29:0], r_radicand[31:30]} - {root, 2'b01};

  // Computation temporaries
  reg signed [31:0] numer;
  reg signed [31:0] tau_calc;
  reg signed [31:0] x_calc;

  always @(posedge clk) begin
    if (rst) begin
      state       <= IDLE;
      busy        <= 1'b0;
      done        <= 1'b0;
      sqrt_step   <= 5'd0;
      x_impact    <= 17'sd0;
      tau_impact  <= 16'd0;
      is_threat   <= 1'b0;
      r_x0        <= 17'sd0;
      r_y0        <= 17'sd0;
      r_vx        <= 16'sd0;
      r_vy        <= 16'sd0;
      r_b         <= 32'sd0;
      r_delta_y   <= 32'sd0;
      r_radicand  <= 32'd0;
      rem         <= 32'd0;
      root        <= 16'd0;
    end else begin
      done <= 1'b0; // Default pulse

      case (state)
        IDLE: begin
          busy <= 1'b0;
          if (start) begin
            busy      <= 1'b1;
            r_x0      <= thr_x;
            r_y0      <= thr_y;
            r_vx      <= thr_vx;
            r_vy      <= thr_vy;
            state     <= SETUP;
          end
        end

        SETUP: begin
          // Compute b = vy - 2, delta_y = max(0, GROUND_Y - y0)
          r_b       <= $signed({{16{r_vy[15]}}, r_vy}) - 32'sd2;
          r_delta_y <= (GROUND_Y > r_y0) ? ($signed({{15{GROUND_Y[16]}}, GROUND_Y}) - $signed({{15{r_y0[16]}}, r_y0})) : 32'sd0;

          // Compute Discriminant: D = b^2 + 8 * delta_y
          // b^2 is always non-negative; 8 * delta_y is non-negative
          r_radicand <= ($signed({{16{r_vy[15]}}, r_vy}) - 32'sd2) * ($signed({{16{r_vy[15]}}, r_vy}) - 32'sd2) +
                        (((GROUND_Y > r_y0) ? (GROUND_Y - r_y0) : 17'd0) << 3);

          rem       <= 32'd0;
          root      <= 16'd0;
          sqrt_step <= 5'd16;
          state     <= SQRT;
        end

        SQRT: begin
          // 16-step integer square root iteration (consuming 2 bits per cycle)
          if (!trial_sub[31]) begin
            rem        <= trial_sub;
            root       <= {root[14:0], 1'b1};
          end else begin
            rem        <= {rem[29:0], r_radicand[31:30]};
            root       <= {root[14:0], 1'b0};
          end
          r_radicand <= {r_radicand[29:0], 2'b00};
          sqrt_step  <= sqrt_step - 5'd1;

          if (sqrt_step == 5'd1) begin
            state <= SOLVE;
          end
        end

        SOLVE: begin
          // Finished square root: root contains sqrt(D).
          // Solve tau = (-b + root) / 4
          numer = -r_b + $signed({16'd0, root});
          if (numer > 0)
            tau_calc = numer >>> 2; // Divide by 4 (2*a)
          else
            tau_calc = 32'sd0;

          // Clamp tau between 1 and 255 frames
          if (tau_calc > 32'sd255)
            tau_calc = 32'sd255;
          else if (tau_calc < 32'sd1)
            tau_calc = 32'sd1;

          tau_impact <= tau_calc[15:0];

          // Pipeline x_impact multiply into registered x_calc
          x_calc <= $signed({{15{r_x0[16]}}, r_x0}) + ($signed({{16{r_vx[15]}}, r_vx}) * tau_calc);
          state  <= FINISH;
        end

        FINISH: begin
          x_impact   <= x_calc[16:0];
          is_threat  <= (x_calc >= DOME_X_MIN && x_calc <= DOME_X_MAX);
          busy       <= 1'b0;
          done       <= 1'b1;
          state      <= IDLE;
        end

        default: state <= IDLE;
      endcase
    end
  end

endmodule
