`timescale 1ns/1ps

// =============================================================================
// Module: sevseg_led_controller
// Purpose: Drives 8-digit 7-segment display and 16 LEDs on Nexys A7-100T.
// Accuracy Formula:
//   Accuracy % = (missiles falling on dome - hit) / (no of missiles falling on dome) * 100
//              = save / (save + hit) * 100
// Conservation Law:
//   Total Missiles = Hit + Save + Ignore
//
// 7-Segment Digit Allocation (AN[7:0]):
//   AN[7:5]: Accuracy % in BCD (e.g., "100" or " 88")
//   AN[4]  : Blank separator
//   AN[3:2]: Total Missiles counter (Tens, Ones)
//   AN[1:0]: Ignored Missiles counter (Tens, Ones)
//
// LED Allocation (LED[15:0]):
//   LED[15:12]: Accuracy Tens (BCD)
//   LED[11:8] : Accuracy Ones (BCD)
//   LED[7:4]  : Total Missiles Ones (BCD)
//   LED[3:0]  : Ignored Missiles Ones (BCD)
// =============================================================================

module sevseg_led_controller (
  input             clk,
  input             rst,
  input      [15:0] total_count,   // Total missiles spawned
  input      [15:0] miss_count,    // Hit (Dome/Turret breaches)
  input      [15:0] ignored_count, // Ignore (Harmless decoys)
  input      [15:0] score,         // Save (Interceptions mid-air)
  output reg [15:0] led,
  output reg [7:0]  an,
  output reg [6:0]  seg,
  output            dp
);
  assign dp = 1'b1; // Decimal point off (active low)

  // 1. Interception Accuracy Calculation
  // Missiles falling on dome actually = save + hit (score + miss_count)
  wire [15:0] dome_threats = score + miss_count;
  wire [31:0] scaled_acc   = score * 32'd100;
  reg  [7:0]  accuracy;     // 0 to 100%

  always @* begin
    if (dome_threats == 16'd0)
      accuracy = 8'd100;
    else
      accuracy = scaled_acc / dome_threats;
  end

  // 2. Compute BCD Digits
  wire [3:0] acc_ones     = accuracy % 10;
  wire [3:0] acc_tens     = (accuracy / 10) % 10;
  wire [3:0] acc_hundreds = (accuracy >= 100) ? 4'd1 : 4'd0;

  wire [3:0] kill_ones      = score % 10;
  wire [3:0] kill_tens      = (score / 10) % 10;
  wire [3:0] kill_hundreds  = (score / 100) % 10;
  wire [3:0] kill_thousands = (score / 1000) % 10;

endmodule
