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
