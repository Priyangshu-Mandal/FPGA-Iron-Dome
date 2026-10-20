`timescale 1ns/1ps

// =============================================================================
// Module: rv32m_div (RV32M Divider Skeleton)
// Purpose: 3-state controller (IDLE, CALC, DONE) for Radix-2 iterative divider.
// Latency: 34 cycles (1 setup + 32 iterations + 1 finalize).
// =============================================================================
module rv32m_div (
  input         clk, rst, start,
  input  [2:0]  f3,           // RISC-V funct3 to determine div/rem and sign
  input  [31:0] a, b,         // a = dividend, b = divisor
  output reg        busy, done,
  output reg [31:0] result
);
  reg [31:0] rem, quo, dvs;
  reg [5:0]  cnt;             // 6-bit counter for 32 iterations
  reg        fin;

  // Next-state logic for Restoring Division
  wire [32:0] rem_sh = {rem, quo[31]};            // Shift left {rem, quo}
  wire        ge     = (rem_sh >= {1'b0, dvs});   // Can we subtract the divisor?
  wire [32:0] rem_nx = ge ? (rem_sh - {1'b0, dvs}) : rem_sh; // Subtract if >=
  wire [31:0] quo_nx = {quo[30:0], ge};           // Shift in the new quotient bit

  always @(posedge clk) begin
    done <= 1'b0;
    if (rst) begin
      busy <= 1'b0; fin <= 1'b0; cnt <= 6'd0;
      rem  <= 32'd0; quo <= 32'd0; dvs <= 32'd0; result <= 32'd0;
    end else if (!busy) begin
      // IDLE: Latch inputs and start calculation
      if (start) begin
        busy <= 1'b1; fin <= 1'b0; cnt <= 6'd0;
        rem  <= 32'd0; quo <= a; dvs <= b;
      end
    end else if (!fin) begin
      // CALC: Step through 32 iteration cycles
      rem <= rem_nx[31:0];
      quo <= quo_nx;
      cnt <= cnt + 6'd1;
      if (cnt == 6'd31) fin <= 1'b1;
    end else begin
      // DONE: Pulse done and return to idle
      result <= quo;
      busy <= 1'b0; fin <= 1'b0; done <= 1'b1;
    end
  end
endmodule
