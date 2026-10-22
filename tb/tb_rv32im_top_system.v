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
    rst = 1; // Release reset (button released, normal running state)
    $display("=== RV32IM IRON DOME SYSTEM SIMULATION STARTED ===");

    // Run for 150 clock cycles to allow MUL, DIV, MEM, MMIO, and VGA to execute
    for (cycle_count = 0; cycle_count < 150; cycle_count = cycle_count + 1) begin
      @(posedge clk);
      #1;
      // Trace PC and key register updates
      if (uut.pipe_u.u_core_5stage.wb_reg_write && uut.pipe_u.u_core_5stage.wb_dest_rd != 0) begin
        $display("[Cycle %0d] WB retired: rd=x%0d, data=0x%08h (%0d)",
                 cycle_count,
                 uut.pipe_u.u_core_5stage.wb_dest_rd,
                 uut.pipe_u.u_core_5stage.wb_data,
                 uut.pipe_u.u_core_5stage.wb_data);
      end
    end

    $display("================================================================================");
    $display("Checking architectural register state after program execution:");
    $display("x1 (ADDI 10)       : exp=10,  got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[1]);
    $display("x2 (ADDI 20)       : exp=20,  got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[2]);
    $display("x3 (MUL 10*20)     : exp=200, got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[3]);
    $display("x4 (ADD 200+10)    : exp=210, got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[4]);
    $display("x5 (DIV 210/10)    : exp=21,  got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[5]);
    $display("x6 (LW from DMEM)  : exp=21,  got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[6]);
    $display("x7 (ADDI x6 + 1)   : exp=22,  got=%0d", uut.pipe_u.u_core_5stage.u_decode.regs[7]);
    $display("x8 (LUI 0x80000)   : exp=0x80000000, got=0x%08h", uut.pipe_u.u_core_5stage.u_decode.regs[8]);
    $display("MMIO Seed Loaded   : exp=10,  got=%0d", uut.u_mmio.seed);
    $display("x9 (MMIO Status)   : got=0x%08h", uut.pipe_u.u_core_5stage.u_decode.regs[9]);
    $display("VGA Timing Sync    : hs=%0b, vs=%0b", vga_hs, vga_vs);
    $display("================================================================================");

    if (uut.pipe_u.u_core_5stage.u_decode.regs[1] == 10  &&
        uut.pipe_u.u_core_5stage.u_decode.regs[2] == 20  &&
        uut.pipe_u.u_core_5stage.u_decode.regs[3] == 200 &&
        uut.pipe_u.u_core_5stage.u_decode.regs[4] == 210 &&
        uut.pipe_u.u_core_5stage.u_decode.regs[5] == 21  &&
        uut.pipe_u.u_core_5stage.u_decode.regs[6] == 21  &&
        uut.pipe_u.u_core_5stage.u_decode.regs[7] == 22  &&
        uut.u_mmio.seed == 10) begin
      $display(">>> ALL TOP-LEVEL PROCESSOR & HARDWARE SUBSYSTEM CHECKS PASSED <<<");
    end else begin
      $display(">>> VERIFICATION FAILED: ARCHITECTURAL STATE MISMATCH <<<");
    end

    $finish;
  end

endmodule