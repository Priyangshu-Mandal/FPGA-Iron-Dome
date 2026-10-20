`timescale 1ns/1ps

// =============================================================================
// Module: rv32m_mul (RV32M Multiplier)
// Purpose: Hardware multiplication for RV32M instructions (MUL, MULH, MULHSU, MULHU).
// 
// Details: 3-stage pipeline mapped to DSP48E1 slices. 
// Uses 33-bit extensions to handle both signed and unsigned operands in one datapath.
// Latency: 3 cycles.
// =============================================================================
module rv32m_mul (
  input         clk, start,
  input  [2:0]  f3,           // RISC-V funct3 field to determine multiply type
  input  [31:0] a, b,         // 32-bit operands
  output reg        done,     // High for 1 cycle when result is ready
  output reg [31:0] result    // 32-bit product (lower or upper half)
);
  // Determine if operands should be treated as signed based on funct3
  wire a_sgn = ~(f3[1] & f3[0]);      // a is signed for MUL, MULH, MULHSU
  wire b_sgn = ~f3[1];                // b is signed for MUL, MULH
  
  // Extend operands to 33 bits to prevent signed overflow logic errors
  reg signed [32:0] ar, br;           
  