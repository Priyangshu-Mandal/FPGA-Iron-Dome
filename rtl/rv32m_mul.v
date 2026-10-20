`timescale 1ns/1ps

module rv32m_mul (
  input         clk, start,
  input  [2:0]  f3,
  input  [31:0] a, b,
  output reg        done,
  output reg [31:0] result
);
  reg signed [32:0] ar, br;
  reg signed [65:0] p;
  reg h0, h1, v0, v1;

  always @(posedge clk) begin
    // Stage 0: Latch inputs
    ar <= $signed({1'b0, a});
    br <= $signed({1'b0, b});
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