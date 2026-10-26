`timescale 1ns/1ps

// =============================================================================
// Module: sevseg_led_controller
// Purpose: Drives 8-digit 7-segment display and 16 LEDs on Nexys A7-100T.
// Accuracy Formula:
//   Accuracy % = (missiles falling on dome - hit) / (no of missiles falling on dome) * 100
//              = save / (save + hit) * 100
// Conservation Law:
//   Total Missiles = Hit + Save + Ignore + Active Threats
//
// 7-Segment Digit Allocation (AN[7:0]):
//   AN[7:4]: Active threat count (Thousands, Hundreds, Tens, Ones)
//   AN[3:0]: Kill score / Interceptions (Thousands, Hundreds, Tens, Ones)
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

  // 2. Compute Active Threats and BCD Digits
  // Upper 4 digits: Live active threat count
  // Lower 4 digits: Confirmed kill score
  wire [15:0] resolved_missiles   = score + miss_count + ignored_count;
  wire [15:0] active_threat_count = (total_count >= resolved_missiles) ? (total_count - resolved_missiles) : 16'd0;
  wire [15:0] kill_score          = score;

  wire [3:0] acc_ones     = accuracy % 10;
  wire [3:0] acc_tens     = (accuracy / 10) % 10;
  wire [3:0] acc_hundreds = (accuracy >= 100) ? 4'd1 : 4'd0;

  wire [3:0] kill_ones      = kill_score % 10;
  wire [3:0] kill_tens      = (kill_score / 10) % 10;
  wire [3:0] kill_hundreds  = (kill_score / 100) % 10;
  wire [3:0] kill_thousands = (kill_score / 1000) % 10;

  wire [3:0] threat_ones      = active_threat_count % 10;
  wire [3:0] threat_tens      = (active_threat_count / 10) % 10;
  wire [3:0] threat_hundreds  = (active_threat_count / 100) % 10;
  wire [3:0] threat_thousands = (active_threat_count / 1000) % 10;

  // 3. Drive 16 LEDs with BCD nibbles (LED[15:8]: Accuracy BCD, LED[7:0]: Kill Count BCD)
  always @(posedge clk or posedge rst) begin
    if (rst) begin
      led <= 16'd0;
    end else begin
      led[3:0]   <= kill_ones; // Kill Count Ones BCD
      led[7:4]   <= kill_tens; // Kill Count Tens BCD
      led[11:8]  <= acc_ones;  // Accuracy Ones BCD
      led[15:12] <= acc_tens;  // Accuracy Tens BCD
    end
  end

  // 4. Multiplex 8 Digits of 7-Segment Display (~1 kHz scan)
  // First 4 Digits (AN[7:4]): Active Threat Count
  // Other 4 Digits (AN[3:0]): Kill Count (Score)
  reg [18:0] scan_cnt;
  always @(posedge clk or posedge rst) begin
    if (rst) scan_cnt <= 19'd0;
    else     scan_cnt <= scan_cnt + 19'd1;
  end

  wire [2:0] digit_sel = scan_cnt[18:16];
  reg [3:0]  current_nibble;

  always @* begin
    case (digit_sel)
      3'd0: begin an = 8'b1111_1110; current_nibble = kill_ones;        end // Digit 0: Kill ones
      3'd1: begin an = 8'b1111_1101; current_nibble = kill_tens;        end // Digit 1: Kill tens
      3'd2: begin an = 8'b1111_1011; current_nibble = kill_hundreds;    end // Digit 2: Kill hundreds
      3'd3: begin an = 8'b1111_0111; current_nibble = kill_thousands;   end // Digit 3: Kill thousands
      3'd4: begin an = 8'b1110_1111; current_nibble = threat_ones;      end // Digit 4: Threat ones
      3'd5: begin an = 8'b1101_1111; current_nibble = threat_tens;      end // Digit 5: Threat tens
      3'd6: begin an = 8'b1011_1111; current_nibble = threat_hundreds;  end // Digit 6: Threat hundreds
      3'd7: begin an = 8'b0111_1111; current_nibble = threat_thousands; end // Digit 7: Threat thousands
    endcase
  end

  // 5. Active-Low 7-Segment Decoder (CA..CG)
  always @* begin
    case (current_nibble)
      4'h0: seg = 7'b100_0000; // 0
      4'h1: seg = 7'b111_1001; // 1
      4'h2: seg = 7'b010_0100; // 2
      4'h3: seg = 7'b011_0000; // 3
      4'h4: seg = 7'b001_1001; // 4
      4'h5: seg = 7'b001_0010; // 5
      4'h6: seg = 7'b000_0010; // 6
      4'h7: seg = 7'b111_1000; // 7
      4'h8: seg = 7'b000_0000; // 8
      4'h9: seg = 7'b001_0000; // 9
      default: seg = 7'b111_1111; // Blank
    endcase
  end

endmodule
