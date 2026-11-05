`timescale 1ns/1ps

// =============================================================================
// Module: renderer (VGA Beam Racing Colorizer)
// Purpose: Computes pixel color combinationally without a framebuffer.
// 
// Details: Uses the exact position of the VGA beam (hc, vc) and checks if
// it falls within the bounding boxes of 6 turrets, active interceptors,
// dome, threat, city skyline, and collision explosion debris.
// =============================================================================
`include "turret_config.vh"

module renderer (
  input  [9:0] hc, vc,                                  // Current VGA beam pixel coordinates
  input  [15:0] sw,                                     // Switches SW[5:0] Turrets, SW[15] Raid Mode (V10)
  input  signed [16:0] thr_x, thr_y,                    // Threat 0 Position
  input  signed [16:0] thr1_x, thr1_y,                  // Threat 1-4 Positions
  input  signed [16:0] thr2_x, thr2_y,
  input  signed [16:0] thr3_x, thr3_y,
  input  signed [16:0] thr4_x, thr4_y,
  input  [4:0]         t_alive,                         // 5 Threats Active Mask
  input  signed [16:0] int0_x, int0_y,                  // Interceptor Positions
  input  signed [16:0] int1_x, int1_y,
  input  signed [16:0] int2_x, int2_y,
  input  signed [16:0] int3_x, int3_y,
  input  signed [16:0] int4_x, int4_y,
  input  signed [16:0] int5_x, int5_y,
  input        thr_alive,
  input  [5:0] int_alive,
  input        particle_on,                             // Hardware particle presence
  input  [11:0] particle_color,                         // Particle thermal gradient color
  input  signed [16:0] exp_x, exp_y,                    // Explosion coordinates
  input  [4:0] exp_timer,                               // Explosion countdown timer (0 to 24)
  output reg [11:0] color                               // 12-bit RGB output (4 bits per channel)
);
  wire signed [11:0] px  = {2'b00, hc};
  wire signed [11:0] py  = {2'b00, vc};
  wire [4:0] act_t = (t_alive != 5'b0) ? t_alive : {4'b0, thr_alive};
  
  // ---------------------------------------------------------------------------
  // 1. Explosion Debris & Fireball Sprite (Missile Collision)
  // ---------------------------------------------------------------------------
  wire exp_active = (exp_timer > 5'd0);
  wire signed [11:0] edx = px - {exp_x[16], exp_x[16:6]};
  wire signed [11:0] edy = py - {exp_y[16], exp_y[16:6]};
  wire signed [11:0] abs_edx = (edx < 12'sd0) ? -edx : edx;
  wire signed [11:0] abs_edy = (edy < 12'sd0) ? -edy : edy;
  wire [11:0] max_ed = (abs_edx > abs_edy) ? abs_edx : abs_edy;
  wire [11:0] min_ed = (abs_edx > abs_edy) ? abs_edy : abs_edx;
  wire [11:0] oct_dist = max_ed + {1'b0, min_ed[11:1]}; // Octagonal Euclidean approx
  wire [11:0] edist = abs_edx + abs_edy;
  wire [11:0] progress = {7'd0, (5'd24 - exp_timer)};   // Expands outward from 0 to 24 px

  // White-hot core flash
  wire in_exp_core = exp_active && (exp_timer >= 5'd14) && (edist <= 12'd4);
  // Expanding circular shockwave ring (octagonal metric)
  wire [11:0] ring_r = {7'd0, progress[4:1]} + 12'd2;   // Radius grows from 2 to 14 px
  wire in_exp_ring = exp_active && (oct_dist >= ring_r - 12'd1) && (oct_dist <= ring_r + 12'd1);
  // Dissipating outer smoke ring in late phase
  wire in_exp_smoke = exp_active && (exp_timer < 5'd10) && (oct_dist >= ring_r) && (oct_dist <= ring_r + 12'd2);
  // Radiating kinetic shrapnel debris particles in 8 directions
  wire in_debris = exp_active && (progress >= 12'd3) && (
    ((abs_edx == progress[4:0]) && (abs_edy <= 12'd1)) ||
    ((abs_edy == progress[4:0]) && (abs_edx <= 12'd1)) ||
    ((abs_edx == progress[4:1]) && (abs_edy == progress[4:1]))
  );

  // ---------------------------------------------------------------------------
  // 2. Up to 5 Simultaneous Threat Missiles (Raid Mode SW[15])
  // ---------------------------------------------------------------------------
  wire signed [11:0] t0dx = px - {thr_x[16],   thr_x[16:6]},  t0dy = py - {thr_y[16],   thr_y[16:6]};
  wire signed [11:0] t1dx = px - {thr1_x[16],  thr1_x[16:6]}, t1dy = py - {thr1_y[16],  thr1_y[16:6]};
  wire signed [11:0] t2dx = px - {thr2_x[16],  thr2_x[16:6]}, t2dy = py - {thr2_y[16],  thr2_y[16:6]};
  wire signed [11:0] t3dx = px - {thr3_x[16],  thr3_x[16:6]}, t3dy = py - {thr3_y[16],  thr3_y[16:6]};
  wire signed [11:0] t4dx = px - {thr4_x[16],  thr4_x[16:6]}, t4dy = py - {thr4_y[16],  thr4_y[16:6]};

  wire signed [11:0] a_t0dx = (t0dx < 12'sd0) ? -t0dx : t0dx, a_t0dy = (t0dy < 12'sd0) ? -t0dy : t0dy;
  wire signed [11:0] a_t1dx = (t1dx < 12'sd0) ? -t1dx : t1dx, a_t1dy = (t1dy < 12'sd0) ? -t1dy : t1dy;
  wire signed [11:0] a_t2dx = (t2dx < 12'sd0) ? -t2dx : t2dx, a_t2dy = (t2dy < 12'sd0) ? -t2dy : t2dy;
  wire signed [11:0] a_t3dx = (t3dx < 12'sd0) ? -t3dx : t3dx, a_t3dy = (t3dy < 12'sd0) ? -t3dy : t3dy;
  wire signed [11:0] a_t4dx = (t4dx < 12'sd0) ? -t4dx : t4dx, a_t4dy = (t4dy < 12'sd0) ? -t4dy : t4dy;

  wire in_thr_core = (act_t[0] && (a_t0dx + a_t0dy <= 12'sd2)) |
                     (act_t[1] && (a_t1dx + a_t1dy <= 12'sd2)) |
                     (act_t[2] && (a_t2dx + a_t2dy <= 12'sd2)) |
                     (act_t[3] && (a_t3dx + a_t3dy <= 12'sd2)) |
                     (act_t[4] && (a_t4dx + a_t4dy <= 12'sd2));

  wire in_thr_body = (act_t[0] && (a_t0dx + a_t0dy <= 12'sd7)) |
                     (act_t[1] && (a_t1dx + a_t1dy <= 12'sd7)) |
                     (act_t[2] && (a_t2dx + a_t2dy <= 12'sd7)) |
                     (act_t[3] && (a_t3dx + a_t3dy <= 12'sd7)) |
                     (act_t[4] && (a_t4dx + a_t4dy <= 12'sd7));

  wire in_thr_trail = (act_t[0] && (a_t0dx <= 12'sd1) && (t0dy >= -12'sd12 && t0dy < -12'sd4)) |
                      (act_t[1] && (a_t1dx <= 12'sd1) && (t1dy >= -12'sd12 && t1dy < -12'sd4)) |
                      (act_t[2] && (a_t2dx <= 12'sd1) && (t2dy >= -12'sd12 && t2dy < -12'sd4)) |
                      (act_t[3] && (a_t3dx <= 12'sd1) && (t3dy >= -12'sd12 && t3dy < -12'sd4)) |
                      (act_t[4] && (a_t4dx <= 12'sd1) && (t4dy >= -12'sd12 && t4dy < -12'sd4));

  // ---------------------------------------------------------------------------
  // 3. 6 Interceptors (Electric Cyan Fuselage + White Hot Core)
  // ---------------------------------------------------------------------------
  wire signed [11:0] i0dx = px - {int0_x[16], int0_x[16:6]}, i0dy = py - {int0_y[16], int0_y[16:6]};
  wire signed [11:0] i1dx = px - {int1_x[16], int1_x[16:6]}, i1dy = py - {int1_y[16], int1_y[16:6]};
  wire signed [11:0] i2dx = px - {int2_x[16], int2_x[16:6]}, i2dy = py - {int2_y[16], int2_y[16:6]};
  wire signed [11:0] i3dx = px - {int3_x[16], int3_x[16:6]}, i3dy = py - {int3_y[16], int3_y[16:6]};
  wire signed [11:0] i4dx = px - {int4_x[16], int4_x[16:6]}, i4dy = py - {int4_y[16], int4_y[16:6]};
  wire signed [11:0] i5dx = px - {int5_x[16], int5_x[16:6]}, i5dy = py - {int5_y[16], int5_y[16:6]};

  wire signed [11:0] a_i0dx = (i0dx < 12'sd0) ? -i0dx : i0dx, a_i0dy = (i0dy < 12'sd0) ? -i0dy : i0dy;
  wire signed [11:0] a_i1dx = (i1dx < 12'sd0) ? -i1dx : i1dx, a_i1dy = (i1dy < 12'sd0) ? -i1dy : i1dy;
  wire signed [11:0] a_i2dx = (i2dx < 12'sd0) ? -i2dx : i2dx, a_i2dy = (i2dy < 12'sd0) ? -i2dy : i2dy;
  wire signed [11:0] a_i3dx = (i3dx < 12'sd0) ? -i3dx : i3dx, a_i3dy = (i3dy < 12'sd0) ? -i3dy : i3dy;
  wire signed [11:0] a_i4dx = (i4dx < 12'sd0) ? -i4dx : i4dx, a_i4dy = (i4dy < 12'sd0) ? -i4dy : i4dy;
  wire signed [11:0] a_i5dx = (i5dx < 12'sd0) ? -i5dx : i5dx, a_i5dy = (i5dy < 12'sd0) ? -i5dy : i5dy;

  wire in_int_core = (int_alive[0] && (a_i0dx + a_i0dy <= 12'sd1)) |
                     (int_alive[1] && (a_i1dx + a_i1dy <= 12'sd1)) |
                     (int_alive[2] && (a_i2dx + a_i2dy <= 12'sd1)) |
                     (int_alive[3] && (a_i3dx + a_i3dy <= 12'sd1)) |
                     (int_alive[4] && (a_i4dx + a_i4dy <= 12'sd1)) |
                     (int_alive[5] && (a_i5dx + a_i5dy <= 12'sd1));

  wire in_int_body = (int_alive[0] && (a_i0dx + a_i0dy <= 12'sd4)) |
                     (int_alive[1] && (a_i1dx + a_i1dy <= 12'sd4)) |
                     (int_alive[2] && (a_i2dx + a_i2dy <= 12'sd4)) |
                     (int_alive[3] && (a_i3dx + a_i3dy <= 12'sd4)) |
                     (int_alive[4] && (a_i4dx + a_i4dy <= 12'sd4)) |
                     (int_alive[5] && (a_i5dx + a_i5dy <= 12'sd4));

  wire in_int_trail = (int_alive[0] && (a_i0dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8)) |
                      (int_alive[1] && (a_i1dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8)) |
                      (int_alive[2] && (a_i2dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8)) |
                      (int_alive[3] && (a_i3dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8)) |
                      (int_alive[4] && (a_i4dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8)) |
                      (int_alive[5] && (a_i5dx <= 12'sd1) && (i0dy > 12'sd3 && i0dy <= 12'sd8));

  // ---------------------------------------------------------------------------
  // 4. Defensive Artillery Turrets & Cannons (Positions: 45, 120, 160, 480, 520, 595)
  // ---------------------------------------------------------------------------
  wire in_t0 = (px >= 12'sd37  && px <= 12'sd53)  && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t1 = (px >= 12'sd112 && px <= 12'sd128) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t2 = (px >= 12'sd152 && px <= 12'sd168) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t3 = (px >= 12'sd472 && px <= 12'sd488) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t4 = (px >= 12'sd512 && px <= 12'sd528) && (py >= 12'sd456 && py <= 12'sd472);
  wire in_t5 = (px >= 12'sd587 && px <= 12'sd603) && (py >= 12'sd456 && py <= 12'sd472);

  wire in_gun0 = (px >= 12'sd44  && px <= 12'sd46)  && (py >= 12'sd450 && py < 12'sd456);
  wire in_gun1 = (px >= 12'sd119 && px <= 12'sd121) && (py >= 12'sd450 && py < 12'sd456);
  wire in_gun2 = (px >= 12'sd159 && px <= 12'sd161) && (py >= 12'sd450 && py < 12'sd456);
  wire in_gun3 = (px >= 12'sd479 && px <= 12'sd481) && (py >= 12'sd450 && py < 12'sd456);
  wire in_gun4 = (px >= 12'sd519 && px <= 12'sd521) && (py >= 12'sd450 && py < 12'sd456);
  wire in_gun5 = (px >= 12'sd594 && px <= 12'sd596) && (py >= 12'sd450 && py < 12'sd456);

  wire in_turret_active   = ((in_t0 | in_gun0) && sw[0]) | ((in_t1 | in_gun1) && sw[1]) | ((in_t2 | in_gun2) && sw[2]) |
                            ((in_t3 | in_gun3) && sw[3]) | ((in_t4 | in_gun4) && sw[4]) | ((in_t5 | in_gun5) && sw[5]);
  wire in_turret_disabled = ((in_t0 | in_gun0) && !sw[0]) | ((in_t1 | in_gun1) && !sw[1]) | ((in_t2 | in_gun2) && !sw[2]) |
                            ((in_t3 | in_gun3) && !sw[3]) | ((in_t4 | in_gun4) && !sw[4]) | ((in_t5 | in_gun5) && !sw[5]);

  // ---------------------------------------------------------------------------
  // 5. Detailed Metropolis Skyline (5 Distinct Towers + Spire + Window Matrices)
  // ---------------------------------------------------------------------------
  // Center Skyscraper with Stepped Penthouse
  wire bld_c_pent = (px >= 12'sd315 && px <= 12'sd325 && py >= 12'sd395 && py < 12'sd415);
  wire bld_c_body = (px >= 12'sd308 && px <= 12'sd332 && py >= 12'sd415 && py <= 12'sd472);
  wire bld_c = bld_c_pent | bld_c_body;
  // West Financial Tower
  wire bld_w1 = (px >= 12'sd280 && px <= 12'sd305 && py >= 12'sd422 && py <= 12'sd472);
  // East Commercial High-Rise
  wire bld_e1 = (px >= 12'sd335 && px <= 12'sd360 && py >= 12'sd426 && py <= 12'sd472);
  // Outer Defense District Blocks
  wire bld_w2 = (px >= 12'sd250 && px <= 12'sd277 && py >= 12'sd440 && py <= 12'sd472);
  wire bld_e2 = (px >= 12'sd363 && px <= 12'sd390 && py >= 12'sd438 && py <= 12'sd472);
  
  wire in_city_bld = (bld_c | bld_w1 | bld_e1 | bld_w2 | bld_e2);
  // Communications mast & red warning beacon
  wire in_spire_beacon = (px >= 12'sd319 && px <= 12'sd321 && py >= 12'sd375 && py <= 12'sd378);
  wire in_spire_pole   = (px == 12'sd320 && py > 12'sd378 && py < 12'sd395);

  // Facade architectural structural columns
  wire in_pillar = in_city_bld && (px == 12'sd250 || px == 12'sd277 || px == 12'sd280 || px == 12'sd305 ||
                                   px == 12'sd308 || px == 12'sd332 || px == 12'sd335 || px == 12'sd360 ||
                                   px == 12'sd363 || px == 12'sd390);

  // Office Window Matrices: warm illuminated gold and cyan terminal rooms
  wire win_cell = (px[2] ^ px[1]) && (py[2:1] == 2'b01);
  wire in_win_gold = in_city_bld && !in_pillar && win_cell && !(px[3] & py[3]);
  wire in_win_cyan = in_city_bld && !in_pillar && win_cell && (px[3] & py[3]);

  // ---------------------------------------------------------------------------
  // 6. Light Blue Energy Shield Dome (Luminous Forcefield Arc + Grid)
  // ---------------------------------------------------------------------------
  wire [11:0] u_dx = (px > 12'sd320) ? (px - 12'sd320) : (12'sd320 - px);
  wire [11:0] u_dy = (py > 12'sd472) ? (py - 12'sd472) : (12'sd472 - py);
  wire [12:0] r_term_x = u_dx * 13'd22;
  wire [12:0] r_term_y = u_dy * 13'd23;
  wire [25:0] ellipse_metric = (r_term_x * r_term_x) + (r_term_y * r_term_y);
  
  // Outer luminous light sky blue forcefield boundary arc
  wire in_dome_arc   = (u_dy <= 12'd220) && (ellipse_metric >= 26'd23800000) && (ellipse_metric <= 26'd25603600);
  // Internal light blue tactical radar grid
  wire in_dome_grid  = (u_dy <= 12'd220) && (ellipse_metric < 26'd23800000) && ((px[4:0] == 5'd0) || (py[4:0] == 5'd0));
  // Translucent light blue energy field glow
  wire in_dome_sheen = (u_dy <= 12'd220) && (ellipse_metric < 26'd23800000);

  // ---------------------------------------------------------------------------
  // 7. Ground Baseline & Procedural Starfield
  // ---------------------------------------------------------------------------
  wire in_gnd_edge = (vc == 10'd472);
  wire in_gnd      = (vc >= 10'd472);
  wire is_star     = (vc < 10'd420) && ((hc[3:0] ^ vc[3:0]) == 4'h9) && ((hc[8:4] ^ (vc[8:4] * 5)) == 5'd17);

  // ---------------------------------------------------------------------------
  // 8. Combinational Z-Index Color Multiplexer
  // ---------------------------------------------------------------------------
  always @* begin
    // Priority 0 (Highest): Explosions & Missile Interceptions
    if      (in_exp_core)         color = 12'hFFA; // White-hot explosion flash
    else if (in_exp_ring)         color = (exp_timer >= 5'd10) ? 12'hFE0 : 12'hF50; // Fiery shockwave cooling
    else if (in_debris)           color = (exp_timer >= 5'd8)  ? 12'hFA1 : 12'hA30; // Outward kinetic sparks
    else if (in_exp_smoke)        color = 12'h544; // Dispersing outer smoke ring
    // Priority 1: Missiles & Rocket Thrusters
    else if (in_thr_core)         color = 12'hFFA; // Threat white-hot kinetic tip
    else if (in_thr_body)         color = 12'hF22; // Threat red diamond warhead
    else if (in_thr_trail)        color = (t0dy >= -12'sd8) ? 12'hFA0 : 12'h755; // Fiery motor plume -> smoke
    else if (in_int_core)         color = 12'hFFF; // Interceptor white core
    else if (in_int_body)         color = 12'h2FF; // Interceptor electric cyan wings
    else if (in_int_trail)        color = 12'h3AF; // Interceptor rocket booster jet
    // Priority 2: Dynamic Hardware Multi-Particle Engine
    else if (particle_on)         color = particle_color; // Multi-Particle Smoke & Explosion Shrapnel
    // Priority 3: Ground Artillery Batteries
    else if (in_turret_active)    color = 12'hFE2; // Active artillery turret & barrel
    else if (in_turret_disabled)  color = 12'h444; // Offline artillery battery
    // Priority 4: City Skyline Silhouettes & Windows
    else if (in_spire_beacon)     color = 12'hF00; // Red obstruction beacon
    else if (in_spire_pole)       color = 12'hCCD; // Steel antenna mast
    else if (in_win_gold)         color = 12'hFE5; // Warm illuminated golden windows
    else if (in_win_cyan)         color = 12'h7EF; // Cyan server room windows
    else if (in_pillar)           color = 12'h668; // Structural facade columns
    else if (in_city_bld)         color = 12'h446; // Building architectural facade
    // Priority 5: Ground Baseline
    else if (in_gnd_edge)         color = 12'h5D5; // High-vis radar horizon edge
    else if (in_gnd)              color = 12'h2A2; // Olive green ground baseline
    // Priority 6: Light Blue Energy Shield Dome
    else if (in_dome_arc)         color = 12'h7DF; // Luminous light sky blue perimeter arc
    else if (in_dome_grid)        color = 12'h49E; // Bright light blue energy grid
    else if (in_dome_sheen)       color = 12'h136; // Translucent light blue energy sheen
    // Priority 7: Night Sky & Stars
    else if (is_star)             color = 12'h779; // Twinkling night sky star
    else                          color = 12'h012; // Deep midnight navy sky
  end

endmodule
