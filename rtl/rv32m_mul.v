// =============================================================================
// Module: rv32m_mul (RV32M Multiplier)
// Purpose: Hardware multiplication for RV32M instructions (MUL, MULH, MULHSU, MULHU).
// Details: 3-stage pipeline mapped to DSP48E1 slices. 
// Uses 33-bit extensions to handle both signed and unsigned operands in one datapath.
// Latency: 3 cycles.
// =============================================================================

`timescale 1ns/1ps

module rv32m_mul (
  input         clk, start,
  input  [2:0]  f3,
  input  [31:0] a, b,
  output reg        done,
  output reg [31:0] result
);
  reg signed [32:0] ar, br;
  // The actual 66-bit product. Tell Vivado explicitly to use DSP slices.
  (* use_dsp = "yes" *) reg signed [65:0] p;
  reg h0, h1, v0, v1;
  // Determine if operands should be treated as signed based on funct3
  wire a_sgn = ~(f3[1] & f3[0]);      // a is signed for MUL, MULH, MULHSU
  wire b_sgn = ~f3[1];                // b is signed for MUL, MULH


  always @(posedge clk) begin
    // Stage 0: Latch inputs
    ar <= $signed({a_sgn & a[31], a});
    br <= $signed({b_sgn & b[31], b});
    h0 <= (f3[1:0] != 2'b00);
    v0 <= start;

    // Stage 1: Product
    p  <= ar * br;
    h1 <= h0;
    v1 <= v0;

    // Stage 2: Output
    result <= h1 ? p[63:32] : p[31:0];
    done   <= v1;
  end
endmodule