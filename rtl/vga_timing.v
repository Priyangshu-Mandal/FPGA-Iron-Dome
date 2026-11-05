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
  output wire  pix_en,           // 25 MHz pixel enable pulse
  output reg   frame_tick        // 1-cycle pulse once per frame
);
  reg [1:0] div;
  assign pix_en = (div == 2'd3); // Pulse high every 4th clock cycle

  always @(posedge clk) begin
    if (rst) begin
      div <= 2'd0; hc <= 10'd0; vc <= 10'd0; frame_tick <= 1'b0;
    end else begin
      div <= div + 2'd1;
      
      // Trigger frame update logic right at the start of the vertical blanking interval
      frame_tick <= pix_en && (hc == 10'd0) && (vc == 10'd480);
      
      if (pix_en) begin
        // Horizontal logic (800 total pixels per line)
        if (hc == 10'd799) begin
          hc <= 10'd0;
          // Vertical logic (525 total lines per frame)
          vc <= (vc == 10'd524) ? 10'd0 : vc + 10'd1;
        end else hc <= hc + 10'd1;
      end
    end
  end

  // Standard VGA Blanking intervals for 640x480 @ 60Hz
  assign hs = ~((hc >= 10'd656) && (hc < 10'd752)); // Active low H-Sync
  assign vs = ~((vc >= 10'd490) && (vc < 10'd492)); // Active low V-Sync
  assign de =  (hc <  10'd640) && (vc < 10'd480);  // High when in visible area
endmodule
