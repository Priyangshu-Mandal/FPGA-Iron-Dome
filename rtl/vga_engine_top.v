`timescale 1ns/1ps

// =============================================================================
// Module: vga_engine_top (VGA Engine Wrapper & Particle Subsystem)
// Purpose: Wires LFSR, timing, 6-turret physics, multi-particle engine, and
//          beam-racing renderer together.
// 
// Details: Registers the final color output on the clock edge to prevent 
// combinational glitching (tearing) on the physical monitor.
// Supports 6 turrets dynamically enabled via SW[5:0], Multi-Threat Raid Mode
// via SW[15] (V10), and hardware multi-particle smoke trails and explosion shrapnel.
// =============================================================================
`include "turret_config.vh"

module vga_engine_top (
  input         clk, rst,
  
  // Board Switch Controls: SW[5:0] Turrets, SW[15] Multi-Threat Raid Mode (V10)
  input  [15:0] sw,
  
  // MMIO Interface
  input         launch, ack, seed_load,
  input  [2:0]  turret_sel,
  input  [31:0] seed,
  input  signed [15:0] cmd_vx, cmd_vy,
  output signed [16:0] thr_x, thr_y,
  output signed [15:0] thr_vx, thr_vy,
  output        thr_alive,
  output [5:0]  int_alive,
  output        int_any_alive,
  output        hit, miss,
  output [15:0] score, frame_cnt,
  output [15:0] total_count, ignored_count, miss_count,
  output [5:0]  cooldown_active,
  output        cooldown_any_active,
  
  // VGA Physical Pins
  output reg [3:0] vga_r, vga_g, vga_b,
  output reg       vga_hs, vga_vs
);
  wire [9:0] hc, vc;
  wire hs, vs, de, frame_tick, pix_en;
  wire [31:0] lfsr;
  wire [4:0]  t_alive;
  wire signed [16:0] t0_x, t0_y, t1_x, t1_y, t2_x, t2_y, t3_x, t3_y, t4_x, t4_y;
  wire signed [16:0] int0_x, int0_y;
  wire signed [16:0] int1_x, int1_y;
  wire signed [16:0] int2_x, int2_y;
  wire signed [16:0] int3_x, int3_y;
  wire signed [16:0] int4_x, int4_y;
  wire signed [16:0] int5_x, int5_y;
  wire signed [16:0] exp_x, exp_y;
  wire [4:0] exp_timer;
  wire [11:0] color;

  // Particle Engine Signals
  wire        particle_on;
  wire [11:0] particle_color;

  // Instantiate Sub-Modules
  lfsr32     u_lfsr (.clk(clk), .rst(rst), .en(1'b1), .load(seed_load), .seed(seed), .q(lfsr));
  
  vga_timing u_tim  (.clk(clk), .rst(rst), .hc(hc), .vc(vc), .hs(hs), .vs(vs), .de(de), .pix_en(pix_en), .frame_tick(frame_tick));
  
  obj_engine u_eng  (
    .clk(clk), .rst(rst), .frame_tick(frame_tick), .lfsr(lfsr),
    .sw(sw),
    .launch(launch), .ack(ack), .turret_sel(turret_sel), .cmd_vx(cmd_vx), .cmd_vy(cmd_vy),
    .thr_x(thr_x), .thr_y(thr_y),
    .thr_vx(thr_vx), .thr_vy(thr_vy),
    .thr_alive(thr_alive),
    .t_alive(t_alive),
    .t0_x(t0_x), .t0_y(t0_y),
    .t1_x(t1_x), .t1_y(t1_y),
    .t2_x(t2_x), .t2_y(t2_y),
    .t3_x(t3_x), .t3_y(t3_y),
    .t4_x(t4_x), .t4_y(t4_y),
    .int_alive(int_alive),
    .int_any_alive(int_any_alive),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .hit(hit), .miss(miss),
    .score(score), .frame_cnt(frame_cnt),
    .total_count(total_count), .ignored_count(ignored_count), .miss_count(miss_count),
    .cooldown_active(cooldown_active),
    .cooldown_any_active(cooldown_any_active),
    .exp_x(exp_x), .exp_y(exp_y),
    .exp_timer(exp_timer)
  );

  // Dedicated Hardware Particle Engine
  particle_engine u_particles (
    .clk(clk), .rst(rst),
    .frame_tick(frame_tick),
    .hit(hit), .miss(miss),
    .hit_x(thr_x), .hit_y(thr_y),
    .thr_x(thr_x), .thr_y(thr_y),
    .thr_alive(thr_alive),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .int_alive(int_alive),
    .lfsr(lfsr),
    .hc(hc), .vc(vc),
    .particle_on(particle_on),
    .particle_color(particle_color)
  );
  
  renderer   u_ren  (
    .hc(hc), .vc(vc),
    .sw(sw),
    .thr_x(t0_x), .thr_y(t0_y),
    .thr1_x(t1_x), .thr1_y(t1_y),
    .thr2_x(t2_x), .thr2_y(t2_y),
    .thr3_x(t3_x), .thr3_y(t3_y),
    .thr4_x(t4_x), .thr4_y(t4_y),
    .t_alive(t_alive),
    .int0_x(int0_x), .int0_y(int0_y),
    .int1_x(int1_x), .int1_y(int1_y),
    .int2_x(int2_x), .int2_y(int2_y),
    .int3_x(int3_x), .int3_y(int3_y),
    .int4_x(int4_x), .int4_y(int4_y),
    .int5_x(int5_x), .int5_y(int5_y),
    .thr_alive(thr_alive),
    .int_alive(int_alive),
    .particle_on(particle_on),
    .particle_color(particle_color),
    .exp_x(exp_x), .exp_y(exp_y),
    .exp_timer(exp_timer),
    .color(color)
  );

  // Output Registration: Align color and sync pulses to the 25 MHz pixel clock boundary
  always @(posedge clk) begin
    if (pix_en) begin
      vga_r  <= de ? color[11:8] : 4'h0;
      vga_g  <= de ? color[7:4]  : 4'h0;
      vga_b  <= de ? color[3:0]  : 4'h0;
      vga_hs <= hs;
      vga_vs <= vs;
    end
  end
endmodule
