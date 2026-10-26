`timescale 1ns/1ps

// =============================================================================
// Module: uart_tx
// Description: Parameterized 8-N-1 UART Serial Transmitter.
// Target: Digilent Nexys A7-100T (100 MHz system clock, 115200 baud).
// =============================================================================
module uart_tx #(
  parameter CLK_FREQ = 100_000_000,
  parameter BAUD     = 115_200
)(
  input  wire       clk,
  input  wire       rst,
  input  wire       start,
  input  wire [7:0] data,
  output reg        tx,
  output wire       busy
);

  localparam CLKS_PER_BIT = CLK_FREQ / BAUD; // Exact 868 clock cycles per bit (<0.16% baud error)

  localparam [1:0]
    S_IDLE  = 2'd0,
    S_START = 2'd1,
    S_DATA  = 2'd2,
    S_STOP  = 2'd3;

  reg [1:0]  state;
  reg [15:0] clk_cnt;
  reg [2:0]  bit_idx;
  reg [7:0]  tx_shift;

  assign busy = (state != S_IDLE) | start;

  always @(posedge clk) begin
    if (rst) begin
      state    <= S_IDLE;
      tx       <= 1'b1;
      clk_cnt  <= 16'd0;
      bit_idx  <= 3'd0;
      tx_shift <= 8'd0;
    end else begin
      case (state)
        S_IDLE: begin
          tx      <= 1'b1;
          clk_cnt <= 16'd0;
          bit_idx <= 3'd0;
          if (start) begin
            tx_shift <= data;
            tx       <= 1'b0; // start bit (active low)
            state    <= S_START;
          end
        end

        S_START: begin
          if (clk_cnt == CLKS_PER_BIT - 1) begin
            clk_cnt  <= 16'd0;
            tx       <= tx_shift[0];
            tx_shift <= {1'b0, tx_shift[7:1]};
            bit_idx  <= 3'd0;
            state    <= S_DATA;
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        S_DATA: begin
          if (clk_cnt == CLKS_PER_BIT - 1) begin
            clk_cnt <= 16'd0;
            if (bit_idx == 3'd7) begin
              tx    <= 1'b1; // stop bit (active high)
              state <= S_STOP;
            end else begin
              bit_idx  <= bit_idx + 3'd1;
              tx       <= tx_shift[0];
              tx_shift <= {1'b0, tx_shift[7:1]};
            end
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        S_STOP: begin
          if (clk_cnt == CLKS_PER_BIT - 1) begin
            clk_cnt <= 16'd0;
            state   <= S_IDLE;
          end else begin
            clk_cnt <= clk_cnt + 16'd1;
          end
        end

        default: state <= S_IDLE;
      endcase
    end
  end

endmodule
