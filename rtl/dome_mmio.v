`timescale 1ns/1ps

// =============================================================================
// Module: dome_mmio (Memory-Mapped I/O Bus & Accelerator Subsystem)
// Purpose: Address decoder interfacing the RV32IM core to the hardware game
//          engine and dedicated equation accelerators (Ballistic Lead Solver,
//          Turret Dispatcher, and CORDIC Vector Normalizer).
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
//
// Hardware Accelerators Register Map (0x40 - 0x58):
// - 0x40 [R/W]: Accelerator Control & Status Register
//   Write: bit 0: bip_manual_start, bit 1: disp_manual_en, bit 2: cordic_manual_start,
//          bit 3: auto_pipeline_en (default 1)
//   Read:  bit 0: bip_busy, bit 1: bip_done, bit 2: bip_is_threat,
//          bit 3: disp_valid, bit 4: disp_turret_available,
//          bit 5: cordic_busy, bit 6: cordic_done, bit 7: auto_solution_ready
// - 0x44 [R/W]: Predicted Ground Impact X Coordinate (Q10.6, sign-extended)
// - 0x48 [R/W]: Predicted Time-to-Impact Tau (frames)
// - 0x4C [R]:   Dispatch Result: bits[2:0] best_turret, bit[3] available, bits[20:4] dist
// - 0x50 [R]:   Solved Launch VX (Q10.6, clamped to +-384)
// - 0x54 [R]:   Solved Launch VY (Q10.6)
// - 0x58 [R]:   CORDIC Telemetry: bits[31:16] Euclidean distance (px), bits[15:0] angle
// =============================================================================
module dome_mmio (
  input         clk, rst,
  input  [7:0]  addr,     // MMIO address offset
  input         we,       // Write enable
  input  [31:0] wdata,    // Data from CPU to Write
  output reg [31:0] rdata,// Data to CPU to Read
  
  // Board Switch State (SW[5:0] Turret Enables, SW[15] Multi-Threat Raid Mode)
  input  [15:0] sw,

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

  // ===========================================================================
  // 1. HARDWARE ACCELERATOR SIGNALS & REGISTERS
  // ===========================================================================
  reg        auto_pipeline_en;
  reg        manual_bip_start;
  reg        manual_disp_en;
  reg        manual_cordic_start;
  reg        auto_solution_ready;

  reg signed [16:0] override_target_x;
  reg [15:0]        override_tau;

  // Ballistic Lead Solver interface
  wire        bip_start;
  wire        bip_busy;
  wire        bip_done;
  wire signed [16:0] bip_x_impact;
  wire [15:0]        bip_tau_impact;
  wire               bip_is_threat;

  // Turret Dispatcher interface
  wire        disp_en;
  wire [2:0]  disp_best_turret;
  wire [16:0] disp_best_dist;
  wire        disp_turret_available;
  wire        disp_valid;

  // CORDIC Engine interface
  wire        cordic_start;
  wire        cordic_busy;
  wire        cordic_done;
  wire signed [15:0] cordic_cmd_vx;
  wire signed [15:0] cordic_cmd_vy;
  wire [16:0]        cordic_dist;
  wire [15:0]        cordic_angle;

  // Selected turret coordinate for CORDIC
  reg signed [16:0] sel_turret_x;
  always @* begin
    case (disp_best_turret)
      3'd0: sel_turret_x = 17'sd2880;  // 45 px << 6
      3'd1: sel_turret_x = 17'sd7680;  // 120 px << 6
      3'd2: sel_turret_x = 17'sd10240; // 160 px << 6
      3'd3: sel_turret_x = 17'sd30720; // 480 px << 6
      3'd4: sel_turret_x = 17'sd33280; // 520 px << 6
      default: sel_turret_x = 17'sd38080; // 595 px << 6 (Turret 5)
    endcase
  end

  // Threat edge detection for auto-trigger
  reg r_thr_alive;
  always @(posedge clk) begin
    if (rst) r_thr_alive <= 1'b0;
    else     r_thr_alive <= thr_alive;
  end
  wire thr_spawned = thr_alive && !r_thr_alive;

  // Autonomous Pipeline Sequencing:
  // Threat Spawn -> BIP Solver -> Dispatcher -> CORDIC Engine -> Solution Ready!
  reg auto_disp_trigger;
  reg auto_cordic_trigger;

  always @(posedge clk) begin
    if (rst) begin
      auto_disp_trigger   <= 1'b0;
      auto_cordic_trigger <= 1'b0;
      auto_solution_ready <= 1'b0;
    end else begin
      auto_disp_trigger   <= 1'b0;
      auto_cordic_trigger <= 1'b0;

      // Clear ready flag when firing, acking, or when threat is neutralized
      if (launch || ack || !thr_alive) begin
        auto_solution_ready <= 1'b0;
      end

      if (auto_pipeline_en) begin
        // When BIP completes and confirms incoming threat, trigger dispatcher
        if (bip_done && bip_is_threat) begin
          auto_disp_trigger <= 1'b1;
        end
        // When dispatcher finishes, trigger CORDIC with optimal battery
        if (disp_valid && disp_turret_available) begin
          auto_cordic_trigger <= 1'b1;
        end
        // When CORDIC completes, solution is 100% verified and ready for firing
        if (cordic_done) begin
          auto_solution_ready <= 1'b1;
        end
      end
    end
  end

  assign bip_start    = manual_bip_start    || (auto_pipeline_en && thr_spawned);
  assign disp_en      = manual_disp_en      || auto_disp_trigger;
  assign cordic_start = manual_cordic_start || auto_cordic_trigger;

  // ===========================================================================
  // 2. ACCELERATOR MODULE INSTANTIATIONS
  // ===========================================================================
  ballistic_lead_solver u_lead_solver (
    .clk(clk),
    .rst(rst),
    .start(bip_start),
    .thr_x(thr_x),
    .thr_y(thr_y),
    .thr_vx(thr_vx),
    .thr_vy(thr_vy),
    .busy(bip_busy),
    .done(bip_done),
    .x_impact(bip_x_impact),
    .tau_impact(bip_tau_impact),
    .is_threat(bip_is_threat)
  );

  turret_dispatcher u_turret_dispatcher (
    .clk(clk),
    .rst(rst),
    .en(disp_en),
    .target_x((override_target_x != 17'sd0) ? override_target_x : bip_x_impact),
    .sw(sw[5:0]),
    .cooldown_active(cooldown_active),
    .int_alive(int_alive),
    .best_turret(disp_best_turret),
    .best_dist(disp_best_dist),
    .turret_available(disp_turret_available),
    .valid(disp_valid)
  );

  cordic_engine u_cordic_engine (
    .clk(clk),
    .rst(rst),
    .start(cordic_start),
    .target_x((override_target_x != 17'sd0) ? override_target_x : bip_x_impact),
    .target_y(17'sd11520), // Mid-air intercept altitude (180 px << 6 = 11520)
    .turret_x(sel_turret_x),
    .turret_y(17'sd29696), // Turret base (464 << 6)
    .tau((override_tau != 16'd0) ? override_tau : ((bip_tau_impact > 16'd20) ? (bip_tau_impact >> 1) : 16'd30)),
    .thr_vx(thr_vx),
    .thr_vy(thr_vy),
    .busy(cordic_busy),
    .done(cordic_done),
    .cmd_vx(cordic_cmd_vx),
    .cmd_vy(cordic_cmd_vy),
    .distance(cordic_dist),
    .angle(cordic_angle)
  );

  // ===========================================================================
  // 3. WRITE LOGIC (Clocked)
  // ===========================================================================
  always @(posedge clk) begin
    // Default pulses to 0
    launch <= 1'b0; ack <= 1'b0; seed_load <= 1'b0; uart_start <= 1'b0;
    manual_bip_start <= 1'b0; manual_disp_en <= 1'b0; manual_cordic_start <= 1'b0;
    
    if (rst) begin
      turret_sel          <= 3'd0;
      cmd_vx              <= 16'sd0; 
      cmd_vy              <= 16'sd0; 
      seed                <= 32'd0; 
      uart_wdata          <= 8'd0;
      auto_pipeline_en    <= 1'b1; // Default auto-pipeline active
      override_target_x   <= 17'sd0;
      override_tau        <= 16'd0;
    end else if (we) begin
      case (addr[7:2])
        6'd0: begin 
          launch     <= wdata[0]; 
          ack        <= wdata[1]; 
          turret_sel <= wdata[4:2]; // Bits 4:2: Turret selection (0..5)
        end // Address 0x00
        6'd6:  cmd_vx <= wdata[15:0];                         // Address 0x18
        6'd7:  cmd_vy <= wdata[15:0];                         // Address 0x1C
        6'd9:  begin seed <= wdata; seed_load <= 1'b1; end    // Address 0x24
        6'd11: begin uart_wdata <= wdata[7:0]; uart_start <= 1'b1; end // Address 0x2C
        
        // Accelerator Registers
        6'd16: begin // Address 0x40 (ACCEL_CTRL)
          manual_bip_start    <= wdata[0];
          manual_disp_en      <= wdata[1];
          manual_cordic_start <= wdata[2];
          auto_pipeline_en    <= wdata[3];
        end
        6'd17: override_target_x <= wdata[16:0];              // Address 0x44 (Override target X)
        6'd18: override_tau      <= wdata[15:0];              // Address 0x48 (Override tau)

        default: ;
      endcase
    end
  end

  // ===========================================================================
  // 4. READ LOGIC (Combinational)
  // ===========================================================================
  always @* begin
    case (addr[7:2])
      // Standard MMIO Registers
      6'd1:    rdata = {sw[15], 8'd0, sw[5:0], cooldown_active, int_alive, cooldown_any_active, miss, hit, int_any_alive, thr_alive}; // Address 0x04 (bit 31 = Raid Mode SW[15])
      6'd2:    rdata = {{15{thr_x[16]}}, thr_x};                 // Address 0x08 (Sign extend)
      6'd3:    rdata = {{15{thr_y[16]}}, thr_y};                 // Address 0x0C
      6'd4:    rdata = {{16{thr_vx[15]}}, thr_vx};               // Address 0x10
      6'd5:    rdata = {{16{thr_vy[15]}}, thr_vy};               // Address 0x14
      6'd6:    rdata = {{16{cmd_vx[15]}}, cmd_vx};               // Address 0x18
      6'd7:    rdata = {{16{cmd_vy[15]}}, cmd_vy};               // Address 0x1C
      6'd8:    rdata = {16'd0, frame_cnt};                       // Address 0x20
      6'd9:    rdata = seed;                                     // Address 0x24
      6'd10:   rdata = {16'd0, score};                           // Address 0x28
      6'd11:   rdata = {31'd0, uart_busy};                       // Address 0x2C (bit 0 = busy)
      6'd12:   rdata = {16'd0, total_count};                     // Address 0x30
      6'd13:   rdata = {16'd0, ignored_count};                   // Address 0x34
      6'd14:   rdata = {16'd0, sw};                              // Address 0x38 (Switch register)

      // Hardware Accelerator Registers (0x40 - 0x58)
      6'd16:   rdata = {24'd0, auto_solution_ready, cordic_done, cordic_busy, disp_turret_available, disp_valid, bip_is_threat, bip_done, bip_busy}; // Address 0x40
      6'd17:   rdata = {{15{bip_x_impact[16]}}, bip_x_impact};   // Address 0x44 (Predicted Ground Impact X)
      6'd18:   rdata = {16'd0, bip_tau_impact};                  // Address 0x48 (Predicted Flight Tau)
      6'd19:   rdata = {11'd0, disp_best_dist[16:0], disp_turret_available, disp_best_turret}; // Address 0x4C (Best Turret & Dist)
      6'd20:   rdata = {{16{cordic_cmd_vx[15]}}, cordic_cmd_vx}; // Address 0x50 (Solved Launch VX)
      6'd21:   rdata = {{16{cordic_cmd_vy[15]}}, cordic_cmd_vy}; // Address 0x54 (Solved Launch VY)
      6'd22:   rdata = {cordic_dist[15:0], cordic_angle[15:0]};   // Address 0x58 (Distance & Elevation Angle)

      default: rdata = 32'd0;
    endcase
  end

endmodule
