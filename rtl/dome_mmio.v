`timescale 1ns/1ps

// =============================================================================
// Module: dome_mmio (Memory-Mapped I/O Bus)
// Purpose: Address decoder interfacing the RV32I core to the hardware engine.
// 
// Details: 
// - Writes: 1 clock cycle latency.
// - Reads: Combinational (0 wait states) directly feeding the CPU bus.
// - Status Register 0x04 reports 6-turret status:
//   bit[0]:     thr_alive
//   bit[1]:     int_any_alive
//   bit[2]:     hit
//   bit[3]:     miss
//   bit[4]:     cooldown_any_active
//   bit[10:5]:  int_alive[5:0] (per-turret flight status)
//   bit[16:11]: cooldown_active[5:0] (per-turret cooldown status)
//   bit[22:17]: sw[5:0] (physical switch enables)
//   bit[31:23]: 0
// - Register 0x00 writes:
//   bit[0]:   launch pulse
//   bit[1]:   ack pulse
//   bit[4:2]: turret_sel[2:0] (0..5 for Turret 0..5)
// - Register 0x2C (UART TX & Status Interface):
//   Write: bit[7:0] = uart_wdata (loads transmit byte and pulses uart_start for 1 cycle)
//   Read:  bit[0]   = uart_busy (1 when UART transmission in progress, 0 when idle)
// =============================================================================
module dome_mmio (
  input         clk, rst,
  input  [7:0]  addr,     // MMIO address offset
  input         we,       // Write enable
  input  [31:0] wdata,    // Data from CPU to Write
  output reg [31:0] rdata,// Data to CPU to Read
  
  // Board Switch State
  input  [5:0]  sw,

  // Control signals (Outputs to Engine)
  output reg        launch, ack, seed_load,
  output reg [2:0]  turret_sel,
  output reg [31:0] seed,
  output reg signed [15:0] cmd_vx, cmd_vy,
  
  // Status signals (Inputs from Engine)
  input  signed [16:0] thr_x, thr_y,
  input  signed [15:0] thr_vx, thr_vy,
  input         thr_alive,
  input  [5:0]  int_alive,
  input         int_any_alive,
  input         hit, miss,
  input  [15:0] score, frame_cnt,
  input  [15:0] total_count, ignored_count,
  input  [5:0]  cooldown_active,
  input         cooldown_any_active,

  // UART Peripheral Interface
  output reg        uart_start,
  output reg [7:0]  uart_wdata,
  input             uart_busy
);
  // --- WRITE LOGIC (Clocked) ---
  always @(posedge clk) begin
    // Default pulses to 0
    launch <= 1'b0; ack <= 1'b0; seed_load <= 1'b0; uart_start <= 1'b0;
    
    if (rst) begin
      turret_sel <= 3'd0;
      cmd_vx <= 16'sd0; cmd_vy <= 16'sd0; seed <= 32'd0; uart_wdata <= 8'd0;
    end else if (we) begin
      // Decode word-aligned address (ignore bottom 2 bits)
      case (addr[7:2])
        6'd0: begin 
          launch     <= wdata[0]; 
          ack        <= wdata[1]; 
          turret_sel <= wdata[4:2]; // Bits 4:2: Turret selection (0..5)
        end // Address 0x00
        6'd6: cmd_vx <= wdata[15:0];                         // Address 0x18
        6'd7: cmd_vy <= wdata[15:0];                         // Address 0x1C
        6'd9: begin seed <= wdata; seed_load <= 1'b1; end    // Address 0x24
        // Address 0x2C: UART TX Byte Register (Writing initiates 115200 baud transmission)
        6'd11: begin uart_wdata <= wdata[7:0]; uart_start <= 1'b1; end
        default: ;
      endcase
    end
  end

  // --- READ LOGIC (Combinational) ---
  always @* begin
    case (addr[7:2])
      6'd1:    rdata = {9'd0, sw, cooldown_active, int_alive, cooldown_any_active, miss, hit, int_any_alive, thr_alive}; // Address 0x04
      6'd2:    rdata = {{15{thr_x[16]}}, thr_x};                 // Address 0x08 (Sign extend)
      6'd3:    rdata = {{15{thr_y[16]}}, thr_y};                 // Address 0x0C
      6'd4:    rdata = {{16{thr_vx[15]}}, thr_vx};               // Address 0x10
      6'd5:    rdata = {{16{thr_vy[15]}}, thr_vy};               // Address 0x14
      6'd6:    rdata = {{16{cmd_vx[15]}}, cmd_vx};               // Address 0x18
      6'd7:    rdata = {{16{cmd_vy[15]}}, cmd_vy};               // Address 0x1C
      6'd8:    rdata = {16'd0, frame_cnt};                       // Address 0x20
      6'd9:    rdata = seed;                                     // Address 0x24
      6'd10:   rdata = {16'd0, score};                           // Address 0x28
      // Address 0x2C: UART Status Register (bit 0 = uart_busy)
      6'd11:   rdata = {31'd0, uart_busy};
      6'd12:   rdata = {16'd0, total_count};                     // Address 0x30
      6'd13:   rdata = {16'd0, ignored_count};                   // Address 0x34
      6'd14:   rdata = {26'd0, sw};                              // Address 0x38 (Switch register)
      default: rdata = 32'd0;
    endcase
  end
endmodule
