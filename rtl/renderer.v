`timescale 1ns/1ps

// =============================================================================
// Module: renderer (VGA Beam Racing Colorizer)
// Purpose: Computes pixel color combinationally without a framebuffer.
// 
// Details: Uses the exact position of the VGA beam (hc, vc) and checks if
// it falls within the bounding boxes of 6 turrets, active interceptors,
// dome, threat, and city skyline.
// Turret color reflects switch state: Amber (12'hFE2) if enabled, Gray (12'h444) if disabled.
// =============================================================================
`include "turret_config.vh"

module renderer (
  input  [9:0] hc, vc,                                  // Current VGA beam pixel coordinates
  input  [5:0] sw,                                      // Turret Enable Switches SW[5:0]
  input  signed [16:0] thr_x, thr_y,                    // Threat Position
  input  signed [16:0] int0_x, int0_y,                  // Interceptor Positions
  input  signed [16:0] int1_x, int1_y,
  input  signed [16:0] int2_x, int2_y,
  input  signed [16:0] int3_x, int3_y,
  input  signed [16:0] int4_x, int4_y,
  input  signed [16:0] int5_x, int5_y,
  input        thr_alive,
  input  [5:0] int_alive,
  output reg [11:0] color                               // 12-bit RGB output (4 bits per channel)
);
  wire signed [11:0] px  = {2'b00, hc};
  wire signed [11:0] py  = {2'b00, vc};
  
  // Threat bounding box
  wire signed [11:0] tdx  = px - {thr_x[16],  thr_x[16:6]};
  wire signed [11:0] tdy  = py - {thr_y[16],  thr_y[16:6]};
  wire in_thr = thr_alive && (tdx > -12'sd8) && (tdx < 12'sd8) && (tdy > -12'sd8) && (tdy < 12'sd8);

   // 6 Interceptors bounding boxes
  wire signed [11:0] i0dx = px - {int0_x[16], int0_x[16:6]};
  wire signed [11:0] i0dy = py - {int0_y[16], int0_y[16:6]};
  wire signed [11:0] i1dx = px - {int1_x[16], int1_x[16:6]};
  wire signed [11:0] i1dy = py - {int1_y[16], int1_y[16:6]};
  wire signed [11:0] i2dx = px - {int2_x[16], int2_x[16:6]};
  wire signed [11:0] i2dy = py - {int2_y[16], int2_y[16:6]};
  wire signed [11:0] i3dx = px - {int3_x[16], int3_x[16:6]};
  wire signed [11:0] i3dy = py - {int3_y[16], int3_y[16:6]};
  wire signed [11:0] i4dx = px - {int4_x[16], int4_x[16:6]};
  wire signed [11:0] i4dy = py - {int4_y[16], int4_y[16:6]};
  wire signed [11:0] i5dx = px - {int5_x[16], int5_x[16:6]};
  wire signed [11:0] i5dy = py - {int5_y[16], int5_y[16:6]};

  wire in_int0 = int_alive[0] && (i0dx > -12'sd4) && (i0dx < 12'sd4) && (i0dy > -12'sd4) && (i0dy < 12'sd4);
  wire in_int1 = int_alive[1] && (i1dx > -12'sd4) && (i1dx < 12'sd4) && (i1dy > -12'sd4) && (i1dy < 12'sd4);
  wire in_int2 = int_alive[2] && (i2dx > -12'sd4) && (i2dx < 12'sd4) && (i2dy > -12'sd4) && (i2dy < 12'sd4);
  wire in_int3 = int_alive[3] && (i3dx > -12'sd4) && (i3dx < 12'sd4) && (i3dy > -12'sd4) && (i3dy < 12'sd4);
  wire in_int4 = int_alive[4] && (i4dx > -12'sd4) && (i4dx < 12'sd4) && (i4dy > -12'sd4) && (i4dy < 12'sd4);
  wire in_int5 = int_alive[5] && (i5dx > -12'sd4) && (i5dx < 12'sd4) && (i5dy > -12'sd4) && (i5dy < 12'sd4);
  wire in_int  = in_int0 | in_int1 | in_int2 | in_int3 | in_int4 | in_int5;

  // 6 Turrets Bounding Boxes (Positions: 45, 120, 160, 480, 520, 595)
  wire in_t0 = (px >= 12'sd37  && px <= 12'sd53)  && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t1 = (px >= 12'sd112 && px <= 12'sd128) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t2 = (px >= 12'sd152 && px <= 12'sd168) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t3 = (px >= 12'sd472 && px <= 12'sd488) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t4 = (px >= 12'sd512 && px <= 12'sd528) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t5 = (px >= 12'sd587 && px <= 12'sd603) && (py >= 12'sd456 && py <= 12'sd472);
