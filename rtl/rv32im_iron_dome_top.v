`timescale 1ns/1ps

// =============================================================================
// Module: rv32im_iron_dome_top (Complete System Wrapper)
// Purpose: The absolute top-level module connecting the CPU to the hardware.
// 
// Details: Integrates 5-stage RV32IM CPU core, dual-port BRAM memory, MMIO 
// crossbar, physics/missile game engine, 640x480 VGA display subsystem, 
// 115200 baud UART telemetry, and 8-digit 7-segment/LED scoreboard driver.
// (Milestone 1 Top SoC Integration)
// =============================================================================
module rv32im_iron_dome_top (
  input         clk,          // 100 MHz oscillator
  input         rst,          // System reset
  
  // Nexys A7 VGA Physical Pins
  output [3:0]  vga_r, vga_g, vga_b,
  output        vga_hs, vga_vs,

  // Nexys A7 USB-UART Physical Pin (D4)
  output        uart_tx,

  // Nexys A7 6 Lower Switches (SW[5:0]) for Turret Enables
  input  [5:0]  sw,

  // Nexys A7 16 LEDs and 8-Digit 7-Segment Display Pins
  output [15:0] led,
  output [7:0]  an,
  output [6:0]  seg,
  output        dp
);

  // ===========================================================================
  // 1. CPU MEMORY BUS SIGNALS (Connecting CPU to Memory/MMIO)
  // ===========================================================================
  wire [31:0] inst_mem_address;
  wire [31:0] inst_mem_read_data;
  
  wire [31:0] dmem_read_address;
  wire [31:0] dmem_write_address;
  wire [31:0] dmem_write_data;
  wire [3:0]  dmem_write_byte;
  wire        dmem_read_ready, dmem_write_ready;
  
  // The multiplexed read data going back into the CPU
  wire [31:0] cpu_read_data; 
  
  // ===========================================================================
  // 2. 5-STAGE RV32IM CPU CORE INSTANTIATION
  // ===========================================================================
  wire [31:0] pc_out;
  wire exception;

  wire        mul_start, mul_done;
  wire [2:0]  mul_f3;
  wire [31:0] mul_a, mul_b, mul_result;
  
  wire        div_start, div_busy, div_done;
  wire [2:0]  div_f3;
  wire [31:0] div_a, div_b, div_result;

  // Nexys A7 red CPU_RESET push-button (C12) is active-low (0 when pressed).
  // Internal core logic uses active-high reset.
  wire sys_rst = ~rst;

  pipeline_5stage pipe_u (
    .clk(clk),
    .reset(rst),
    .stall(1'b0),
    .exception(exception),
    .pc_out(pc_out),
    
    // Instruction fetch
    .inst_mem_is_valid(1'b1),
    .inst_mem_address(inst_mem_address),
    .inst_mem_read_data(inst_mem_read_data),

    // Data memory interface (muxed below)
    .dmem_read_data_temp(cpu_read_data), 
    .dmem_write_valid(1'b1),
    .dmem_read_valid(1'b1),
    
    // Memory control outputs
    .dmem_read_ready(dmem_read_ready),
    .dmem_read_address(dmem_read_address),
    .dmem_write_ready(dmem_write_ready),
    .dmem_write_address(dmem_write_address),
    .dmem_write_data(dmem_write_data),
    .dmem_write_byte(dmem_write_byte),
    .mul_start(mul_start),
    .mul_f3(mul_f3),
    .mul_a(mul_a),
    .mul_b(mul_b),
    .mul_done(mul_done),
    .mul_result(mul_result),
    .div_start(div_start),
    .div_f3(div_f3),
    .div_a(div_a),
    .div_b(div_b),
    .div_busy(div_busy),
    .div_done(div_done),
    .div_result(div_result)
  );

  // ===========================================================================
  // 3. INSTRUCTION & DATA MEMORIES
  // ===========================================================================
  instr_mem IMEM (
    .clk(clk),
    .pc(inst_mem_address),
    .instr(inst_mem_read_data)
  );

  wire [31:0] ram_rdata; // Data read purely from BRAM
  data_mem DMEM (
    .clk(clk),
    .re(dmem_read_ready),
    .raddr(dmem_read_address),
    .rdata(ram_rdata),
    .we(dmem_write_ready),
    .waddr(dmem_write_address),
    .wdata(dmem_write_data),
    .wstrb(dmem_write_byte)
  );

  // ===========================================================================
  // 4. MEMORY-MAPPED I/O (MMIO) DECODING & MULTIPLEXING CROSSBAR
  // ===========================================================================
  // Address decoding crossbar: route addresses < 0x80000000 to BRAM
  // and addresses >= 0x80000000 to dome_mmio bus.
  wire        is_mmio_read  = (dmem_read_address[31:28] == 4'h8) && dmem_read_ready;
  wire        is_mmio_write = (dmem_write_address[31:28] == 4'h8) && dmem_write_ready;
  
  wire [7:0]  mmio_addr = is_mmio_write ? dmem_write_address[7:0] : dmem_read_address[7:0];
  wire [31:0] mmio_rdata;

  // MUX: If reading from MMIO space, send mmio_rdata to CPU. Otherwise send ram_rdata.
  assign cpu_read_data = is_mmio_read ? mmio_rdata : ram_rdata;

  // ===========================================================================
  // 5. HARDWARE ACCELERATORS (M-Extension Accelerators)
  // ===========================================================================
  rv32m_mul u_mul (
    .clk(clk), .start(mul_start), .f3(mul_f3),
    .a(mul_a), .b(mul_b), .done(mul_done), .result(mul_result)
  );

  rv32m_div u_div (
    .clk(clk), .rst(sys_rst), .start(div_start), .f3(div_f3),
    .a(div_a), .b(div_b), .busy(div_busy), .done(div_done), .result(div_result)
  );

  // ===========================================================================
  // 6. IRON DOME GAME ENGINE & MMIO INTERCONNECT
  // ===========================================================================
  wire        launch, ack, seed_load;
  wire [2:0]  turret_sel;
  wire [31:0] seed;
  wire signed [15:0] cmd_vx, cmd_vy;
  
  wire signed [16:0] thr_x, thr_y;
  wire signed [15:0] thr_vx, thr_vy;
  wire        thr_alive;
  wire [5:0]  int_alive;
  wire        int_any_alive;
  wire        hit, miss;
  wire [15:0] score, frame_cnt;
  wire [15:0] total_count, ignored_count, miss_count;
  wire [5:0]  cooldown_active;
  wire        cooldown_any_active;

  // UART Peripheral Interface Wires (wired in Commit #83)
  wire        uart_start;
  wire [7:0]  uart_wdata;
  wire        uart_busy;

  dome_mmio u_mmio (
    .clk(clk), .rst(sys_rst),
    .addr(mmio_addr), .we(is_mmio_write), .wdata(dmem_write_data), .rdata(mmio_rdata),
    .sw(sw),
    .launch(launch), .ack(ack), .seed_load(seed_load), .seed(seed),
    .turret_sel(turret_sel),
    .cmd_vx(cmd_vx), .cmd_vy(cmd_vy),
    .thr_x(thr_x), .thr_y(thr_y), .thr_vx(thr_vx), .thr_vy(thr_vy),
    .thr_alive(thr_alive), .int_alive(int_alive), .int_any_alive(int_any_alive), .hit(hit), .miss(miss),
    .score(score), .frame_cnt(frame_cnt),
    .total_count(total_count), .ignored_count(ignored_count),
    .cooldown_active(cooldown_active), .cooldown_any_active(cooldown_any_active),
    .uart_start(uart_start), .uart_wdata(uart_wdata), .uart_busy(uart_busy)
  );

  // ===========================================================================
  // 7. UART SERIAL TELEMETRY TRANSMITTER (115200 BAUD, 8N1)
  // ===========================================================================
  uart_tx #(
    .CLK_FREQ(100_000_000),
    .BAUD(115_200)
  ) u_uart (
    .clk(clk),
    .rst(sys_rst),
    .start(uart_start),
    .data(uart_wdata),
    .tx(uart_tx),
    .busy(uart_busy)
  );

  // ===========================================================================
  // 8. VGA GRAPHICS ENGINE & OBJECT COMPOSITOR (640x480 @ 60Hz)
  // ===========================================================================
  vga_engine_top u_engine (
    .clk(clk), .rst(sys_rst),
    .sw(sw),
    .launch(launch), .ack(ack), .seed_load(seed_load), .seed(seed),
    .turret_sel(turret_sel),
    .cmd_vx(cmd_vx), .cmd_vy(cmd_vy),
    .thr_x(thr_x), .thr_y(thr_y), .thr_vx(thr_vx), .thr_vy(thr_vy),
    .thr_alive(thr_alive), .int_alive(int_alive), .int_any_alive(int_any_alive), .hit(hit), .miss(miss),
    .score(score), .frame_cnt(frame_cnt),
    .total_count(total_count), .ignored_count(ignored_count), .miss_count(miss_count),
    .cooldown_active(cooldown_active), .cooldown_any_active(cooldown_any_active),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b),
    .vga_hs(vga_hs), .vga_vs(vga_vs)
  );

  // ===========================================================================
  // 9. SEVEN-SEGMENT DISPLAY & STATUS LED CONTROLLER
  // ===========================================================================
  // Slide Switch Debug Mode & Display Mapping:
  // SW[5:0] dynamically enables/disables defensive batteries 0 through 5.
  // 7-segment display shows live Interception Accuracy % and Kill Score.
  sevseg_led_controller u_display (
    .clk(clk),
    .rst(sys_rst),
    .total_count(total_count),
    .miss_count(miss_count),
    .ignored_count(ignored_count),
    .score(score),
    .led(led),
    .an(an),
    .seg(seg),
    .dp(dp)
  );

endmodule

