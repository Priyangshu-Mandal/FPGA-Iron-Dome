// =============================================================================
// Header: turret_config.vh
// Purpose: Centralized Physical Geometry and Cooldown Timings for 6 Turrets.
//          Mirrored directly in sim/vid.html for instant safe tuning.
// =============================================================================
`ifndef TURRET_CONFIG_VH
`define TURRET_CONFIG_VH

// Number of turrets
`define NUM_TURRETS 6

// Turret Pixel X Coordinates
`define TURRET_0_X_PX 10'd45
`define TURRET_1_X_PX 10'd120
`define TURRET_2_X_PX 10'd160
`define TURRET_3_X_PX 10'd480
`define TURRET_4_X_PX 10'd520
`define TURRET_5_X_PX 10'd595

// Turret Fixed-Point Q10.6 Coordinates (Value << 6)
`define TURRET_0_X_FP 17'sd2880   // 45  * 64
`define TURRET_1_X_FP 17'sd7680   // 120 * 64
`define TURRET_2_X_FP 17'sd10240  // 160 * 64
`define TURRET_3_X_FP 17'sd30720  // 480 * 64
`define TURRET_4_X_FP 17'sd33280  // 520 * 64
`define TURRET_5_X_FP 17'sd38080  // 595 * 64
`define TURRET_Y_FP   17'sd29696  // 464 * 64 (Turret baseline)

// Cooldown timing (1 ms = 100,000 clock cycles at 100 MHz sys_clk)
`define TURRET_COOLDOWN_CYCLES 17'd100_000

// Ballistic gravity (0.0625 px/frame^2 in Q10.6: 4/64)
`define BALLISTIC_GRAVITY 16'sd4

`endif
