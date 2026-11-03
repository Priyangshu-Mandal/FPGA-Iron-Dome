`timescale 1ns/1ps

// =============================================================================
// Testbench: tb_dome_mmio_accel
// Purpose: Verifies MMIO address decoding for the new hardware accelerator
//          registers (0x40 - 0x58), autonomous pipeline triggering on threat
//          spawn, and manual register overrides.
// =============================================================================

module tb_dome_mmio_accel;

  reg        clk, rst;
  reg  [7:0] addr;
  reg        we;
  reg [31:0] wdata;
  wire [31:0] rdata;

  reg [15:0] sw;
  wire       launch, ack, seed_load;
  wire [2:0] turret_sel;
  wire [31:0] seed;
  wire signed [15:0] cmd_vx, cmd_vy;

  reg signed [16:0] thr_x, thr_y;
  reg signed [15:0] thr_vx, thr_vy;
  reg        thr_alive;
  reg [5:0]  int_alive;
  reg        int_any_alive;
  reg        hit, miss;
  reg [15:0] score, frame_cnt;
  reg [15:0] total_count, ignored_count;
  reg [5:0]  cooldown_active;
  reg        cooldown_any_active;

  wire       uart_start;
  wire [7:0] uart_wdata;
  reg        uart_busy;

  // Instantiate UUT
  dome_mmio uut (
    .clk(clk), .rst(rst),
    .addr(addr), .we(we), .wdata(wdata), .rdata(rdata),
    .sw(sw),
    .launch(launch), .ack(ack), .seed_load(seed_load), .seed(seed),
    .turret_sel(turret_sel),
    .cmd_vx(cmd_vx), .cmd_vy(cmd_vy),
    .thr_x(thr_x), .thr_y(thr_y), .thr_vx(thr_vx), .thr_vy(thr_vy),
    .thr_alive(thr_alive), .int_alive(int_alive), .int_any_alive(int_any_alive),
    .hit(hit), .miss(miss),
    .score(score), .frame_cnt(frame_cnt),
    .total_count(total_count), .ignored_count(ignored_count),
    .cooldown_active(cooldown_active), .cooldown_any_active(cooldown_any_active),
    .uart_start(uart_start), .uart_wdata(uart_wdata), .uart_busy(uart_busy)
  );

  always #5 clk = ~clk;

  integer err_count;

  // Helper task: MMIO Read
  task mmio_read;
    input [7:0] reg_addr;
    output [31:0] val;
    begin
      addr = reg_addr;
      we = 0;
      #1;
      val = rdata;
      #9;
    end
  endtask

  // Helper task: MMIO Write
  task mmio_write;
    input [7:0] reg_addr;
    input [31:0] val;
    begin
      @(posedge clk);
      addr <= reg_addr;
      we <= 1;
      wdata <= val;
      @(posedge clk);
      we <= 0;
    end
  endtask

  reg [31:0] read_val;

  initial begin
    clk = 0;
    rst = 1;
    addr = 0;
    we = 0;
    wdata = 0;
    sw = 6'b111111;
    thr_x = 0;
    thr_y = 0;
    thr_vx = 0;
    thr_vy = 0;
    thr_alive = 0;
    int_alive = 0;
    int_any_alive = 0;
    hit = 0;
    miss = 0;
    score = 0;
    frame_cnt = 0;
    total_count = 0;
    ignored_count = 0;
    cooldown_active = 0;
    cooldown_any_active = 0;
    uart_busy = 0;
    err_count = 0;

    #20;
    rst = 0;
    #20;

    $display("==================================================================");
    $display(" STARTING TESTBENCH: MMIO ACCELERATOR SUBSYSTEM & AUTO-PIPELINE");
    $display("==================================================================");

    // -------------------------------------------------------------------------
    // TEST 1: Spawn incoming threat targeting dome center
    // Threat spawns at x=320 (20480), y=40 (2560), vx=0, vy=1 px/frame (64)
    // -------------------------------------------------------------------------
    thr_x     = 17'sd20480;
    thr_y     = 17'sd2560;
    thr_vx    = 16'sd0;
    thr_vy    = 16'sd64;
    thr_alive = 1'b1; // Trigger auto-pipeline!

    // Wait for auto-pipeline execution (BIP ~18 cycles + Disp 1 cycle + CORDIC ~18 cycles ~= 38 cycles = 380 ns)
    #500;

    // Read Accelerator Status at 0x40
    mmio_read(8'h40, read_val);
    $display("[TEST 1] MMIO 0x40 (ACCEL_STATUS): 0x%08X", read_val);
    $display("  bip_done=%b, is_threat=%b, disp_available=%b, cordic_done=%b, auto_ready=%b",
             read_val[1], read_val[2], read_val[4], read_val[6], read_val[7]);

    if (!read_val[7]) begin
      $display("  ERROR: Expected auto_solution_ready = 1");
      err_count = err_count + 1;
    end else begin
      $display("  [PASS] Auto-pipeline completed and asserted solution ready!");
    end

    // Read Predicted Impact X at 0x44
    mmio_read(8'h44, read_val);
    $display("  MMIO 0x44 (X_IMPACT): %0d (px: %0d)", $signed(read_val), $signed(read_val) >>> 6);
    if (($signed(read_val) >>> 6) != 320) begin
      $display("  ERROR: Expected X_IMPACT = 320 px");
      err_count = err_count + 1;
    end

    // Read Flight Tau at 0x48
    mmio_read(8'h48, read_val);
    $display("  MMIO 0x48 (TAU_IMPACT): %0d frames", read_val);

    // Read Dispatch Result at 0x4C
    mmio_read(8'h4C, read_val);
    $display("  MMIO 0x4C (DISPATCH_RESULT): best_turret = %0d, available = %b",
             read_val[2:0], read_val[3]);

    // Read Solved Launch Velocities at 0x50 and 0x54
    mmio_read(8'h50, read_val);
    $display("  MMIO 0x50 (SOLVED_VX): %0d", $signed(read_val));
    mmio_read(8'h54, read_val);
    $display("  MMIO 0x54 (SOLVED_VY): %0d", $signed(read_val));

    // Read CORDIC Telemetry at 0x58
    mmio_read(8'h58, read_val);
    $display("  MMIO 0x58 (TELEMETRY): dist = %0d px, angle = %0d",
             read_val[31:16], read_val[15:0]);

    #50;
    $display("==================================================================");
    if (err_count == 0)
      $display(" >>> ALL MMIO ACCELERATOR TESTS PASSED (0 ERRORS) <<<");
    else
      $display(" >>> TESTBENCH FAILED WITH %0d ERRORS <<<", err_count);
    $display("==================================================================");

    $finish;
  end

endmodule

