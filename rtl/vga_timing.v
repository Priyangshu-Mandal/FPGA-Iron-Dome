`timescale 1ns/1ps

// =============================================================================
// Module: vga_timing (VGA Synchronization Generator)
// Purpose: Generates exact timing pulses for a 640x480 @ 60Hz display.
// 
// Details: 
// - Input clock is 100 MHz.
// - Divides clock by 4 to create a 25 MHz pixel enable pulse.
// - Asserts frame_tick precisely once at the end of the visible frame.
// =============================================================================
module vga_timing (
  input        clk, rst,
  output reg [9:0] hc, vc,       // Horizontal and Vertical Counters
  output       hs, vs, de,       // H-Sync, V-Sync, Display Enable
  output reg   frame_tick        // 1-cycle pulse once per frame
);
  reg [1:0] div;
  wire pix_en = (div == 2'd3); // Pulse high every 4th clock cycle

  always @(posedge clk) begin
    if (rst) begin
      div <= 2'd0; hc <= 10'd0; vc <= 10'd0; frame_tick <= 1'b0;
    end else begin
      div <= div + 2'd1;