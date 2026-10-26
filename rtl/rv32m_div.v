`timescale 1ns/1ps

// =============================================================================
// Module: rv32m_div (RV32M Divider)
// Purpose: Hardware division for RV32M instructions (DIV, DIVU, REM, REMU).
// 
// Details: Radix-2 restoring divider.
// Latency: 34 cycles (1 setup + 32 iterations + 1 finalize).
// =============================================================================
module rv32m_div (
  input         clk, rst, start,
  input  [2:0]  f3,           // RISC-V funct3 to determine div/rem and sign
  input  [31:0] a, b,         // a = dividend, b = divisor
  output reg        busy, done,
  output reg [31:0] result
);
  // Determine sign based on funct3
  wire sgn   = ~f3[0];
  wire a_neg = sgn & a[31];
  wire b_neg = sgn & b[31];
  
  // Work with absolute values internally
  wire [31:0] abs_a = a_neg ? -a : a;
  wire [31:0] abs_b = b_neg ? -b : b;

  reg [31:0] rem, quo, dvs;
  reg [5:0]  cnt; // 6-bit counter for 32 iterations
  reg        neg_q, neg_r, want_rem, fin;

  // Next-state logic for Restoring Division
  wire [32:0] rem_sh = {rem, quo[31]};            // Shift left {rem, quo}
  wire        ge     = (rem_sh >= {1'b0, dvs});   // Can we subtract the divisor?
  wire [32:0] rem_nx = ge ? (rem_sh - {1'b0, dvs}) : rem_sh; // Subtract if >=
  wire [31:0] quo_nx = {quo[30:0], ge};           // Shift in the new quotient bit

  always @(posedge clk) begin
    done <= 1'b0; // Default pulse
    if (rst) begin
      busy <= 1'b0; fin <= 1'b0;
    end else if (!busy) begin
      // --- CYCLE 0: Setup ---
      if (start) begin
        if (b == 32'd0) begin                      
          // RISC-V Edge Case: Fast-path abort for Divide by Zero
          result <= f3[1] ? a : 32'hFFFF_FFFF;
          done   <= 1'b1;
        end else begin
          busy <= 1'b1; fin <= 1'b0; cnt <= 6'd0;
          rem  <= 32'd0; quo <= abs_a; dvs <= abs_b;
          neg_q <= a_neg ^ b_neg; // Quotient is negative if signs differ                 
          neg_r <= a_neg;         // Remainder matches dividend sign                 
          want_rem <= f3[1];      // funct3[1] determines if we want remainder
        end
      end
    end else if (!fin) begin
      // --- CYCLES 1 to 32: Iterate ---
      rem <= rem_nx[31:0]; 
      quo <= quo_nx; 
      cnt <= cnt + 6'd1;
      if (cnt == 6'd31) fin <= 1'b1; // Finished 32 iterations
    end else begin
      // --- CYCLE 33: Finalize ---
      // Apply signs and select either quotient or remainder
      result <= want_rem ? (neg_r ? -rem : rem) : (neg_q ? -quo : quo);
      busy <= 1'b0; fin <= 1'b0; done <= 1'b1;
    end
  end
endmodule
