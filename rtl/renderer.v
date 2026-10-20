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

  