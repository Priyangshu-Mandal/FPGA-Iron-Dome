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
   
  always @(posedge clk) begin
    if (rst)       
      q <= 32'hACE1_2025; // Default non-zero seed on reset
    else if (load) 
      q <= (seed == 32'd0) ? 32'd1 : seed; // Prevent all-zero lock-up state
    else if (en)   
      q <= {q[30:0], fb}; // Shift left by 1, append feedback bit
  end
endmodule
