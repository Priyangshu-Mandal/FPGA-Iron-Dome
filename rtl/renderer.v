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

  // Enhanced delta-shaped missile heads and aiming reticle geometry:
  wire signed [11:0] abs_tdx = (tdx < 0) ? -tdx : tdx;
  wire in_delta_head = (tdy <= 0) && (abs_tdx <= (12'sd8 + (tdy >>> 1)));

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
  
  wire in_turret_active   = (in_t0 && sw[0]) | (in_t1 && sw[1]) | (in_t2 && sw[2]) |
                            (in_t3 && sw[3]) | (in_t4 && sw[4]) | (in_t5 && sw[5]);
  wire in_turret_disabled = (in_t0 && !sw[0]) | (in_t1 && !sw[1]) | (in_t2 && !sw[2]) |
                            (in_t3 && !sw[3]) | (in_t4 && !sw[4]) | (in_t5 && !sw[5]);

  // Ground floor
  wire in_gnd  = (vc >= 10'd472);
  
  // In rtl/renderer.v, INSERT around line 75 (above Dome & City section):
  // Visual defense dome perimeter and city building parameters:
  localparam DOME_CENTER_X = 12'sd320;
  localparam DOME_BASE_Y   = 12'sd472;
  localparam DOME_RADIUS_Y = 12'sd220;
  // Dome & City

  // Sky Background Color: 12'h012 (Deep Navy / Military Radar Sky)
  // Dome Shield Arc:      12'h124 (Faint Blue Energy Dome Shield)

  wire [11:0] u_dx = (px > 12'sd320) ? (px - 12'sd320) : (12'sd320 - px);
  wire [11:0] u_dy = (py > 12'sd472) ? (py - 12'sd472) : (12'sd472 - py);
  wire [12:0] r_term_x = u_dx * 13'd22;
  wire [12:0] r_term_y = u_dy * 13'd23;
  wire [25:0] ellipse_metric = (r_term_x * r_term_x) + (r_term_y * r_term_y);
  wire in_dome = (u_dy <= 12'd220) && (ellipse_metric <= 26'd25603600);
  wire in_city = (u_dx < 12'd36) && (py > 12'sd440) && (py <= 12'sd472);

  always @* begin
    if      (in_thr)              color = 12'hF22; // Red Threat
    else if (in_int)              color = 12'h2FF; // Cyan Interceptor
    else if (in_turret_active)    color = 12'hFE2; // Amber Active Turret
    else if (in_turret_disabled)  color = 12'h444; // Dim Gray Offline Turret
    else if (in_city)             color = 12'h677; // Grey City Buildings
    else if (in_gnd)              color = 12'h2A2; // Green Ground Floor
    else if (in_dome)             color = 12'h124; // Faint Blue Energy Dome Shield
    else                          color = 12'h012; // Dark Sky Background
  end
endmodule