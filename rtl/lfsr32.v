`timescale 1ns/1ps

// =============================================================================
// Module: lfsr32 (Linear Feedback Shift Register)
// Purpose: Generates a 32-bit pseudo-random sequence for threat spawning.
// 
// Details: Uses a Fibonacci LFSR with a maximal-length polynomial. 
// It shifts left every cycle and XORs specific taps to create the new bit.
// =============================================================================
module lfsr32 (
  input         clk, rst, en, load,
  input  [31:0] seed,
  output reg [31:0] q
);
  // Feedback taps at 32, 22, 2, 1 (1-indexed)
  wire fb = q[31] ^ q[21] ^ q[1] ^ q[0];
