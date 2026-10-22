`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_rv32im_top_system
// Target   : Full System Simulation (CPU + MMIO + VGA + UART + LFSR + Turrets)
// =============================================================================
module tb_rv32im_top_system;

  reg clk;
  reg rst; // Nexys A7 active-low button (CPU_RESETN)
  reg [5:0] sw; // 6 lower switches for turret enable

  wire [3:0]  vga_r, vga_g, vga_b;
  wire        vga_hs, vga_vs;
  wire        uart_tx;
  wire [15:0] led;
  wire [7:0]  an;
  wire [6:0]  seg;
  wire        dp;

  // 100 MHz clock (10 ns period)
  always #5 clk = ~clk;

  // Instantiate top level
  rv32im_iron_dome_top uut (
    .clk(clk),
    .rst(rst),
    .vga_r(vga_r),
    .vga_g(vga_g),
    .vga_b(vga_b),
    .vga_hs(vga_hs),
    .vga_vs(vga_vs),
    .uart_tx(uart_tx),
    .sw(sw),
    .led(led),
    .an(an),
    .seg(seg),
    .dp(dp)
  );

  integer cycle_count = 0;
  integer f_test = 0;

  initial begin
    // Initialize inputs
    clk = 0;
    rst = 0; // Assert reset (active-low button pressed)
    sw  = 6'b111111; // Enable all 6 turrets

    // Load assembled test program into IMEM (checks local xsim dir, then mem/ dir)
    f_test = $fopen("test_rv32im.hex", "r");
    if (f_test != 0) begin
      $fclose(f_test);
      $readmemh("test_rv32im.hex", uut.IMEM.imem);
    end else begin
      $readmemh("mem/test_rv32im.hex", uut.IMEM.imem);
    end

    #50;
    @(negedge clk);