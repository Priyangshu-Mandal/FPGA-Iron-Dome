# =============================================================================
# File: sw/iron_dome_player.s
#
# Iron Dome autonomous fire-control firmware for the in-house RV32IM core.
# Target: `pipe` 5-stage pipelined CPU @ 100 MHz (rtl/pipeline_5stage/).
#
# The CPU is the targeting computer for the hardware game engine
# (rtl/obj_engine.v) via the MMIO bridge (rtl/dome_mmio.v) at 0x8000_0000:
#
#   1. Wait for the engine to spawn a threat (status.thr_alive).
#   2. Snapshot threat position/velocity (Q10.6 fixed point) + frame count.
#   3. Forward-simulate its arc using the SAME discrete physics the hardware
#      uses (pos += vel; vel += GRAVITY; once per 60 Hz frame):
#        - arc enters the dome ellipse or a turret self-defense window
#          -> it is a real threat, we must shoot it down;
#        - arc flies offscreen / lands short -> harmless decoy, do nothing
#          (the engine will count it as "ignored" by itself).
#   4. For a real threat, search (turret, time-of-flight tau) for a launch
#      solution. Because gravity accelerates threat and interceptor
#      identically, relative acceleration is zero and the rendezvous is
#      linear in tau (same idea as sim/missile_generator.py):
#          cmd_vx = thr_vx + (thr_x(tau) - turret_x) / tau
#          cmd_vy = thr_vy + (thr_y      - BASE_Y  ) / tau
#      Accept only solutions whose |cmd_vx| fits the hardware clamp
#      (+-384 = +-6 px/frame) and whose intercept altitude is inside the
#      140..235 px band; keep the lowest-penalty one.
#   5. Write cmd_vx/cmd_vy, pulse `launch`, report on UART, wait for the
#      hit/miss flag, report again and pulse `ack` so the engine clears it.
#
# All arithmetic is plain 32-bit integer math on Q10.6 values; the MUL/DIV
# instructions are executed by the hardware accelerators (rv32m_mul/div).
#
# Build (from the repo root):
#   python3 tools/rvasm.py sw/iron_dome_player.s mem/imem.hex
# =============================================================================

# ---- MMIO register offsets (from base in s0); see rtl/dome_mmio.v ----------
    .equ REG_CTRL,   0x00   # W: bit0 launch, bit1 ack, bits[4:2] turret_sel
    .equ REG_STATUS, 0x04   # R: bit0 thr_alive | bit1 int_any | bit2 hit |
                            #    bit3 miss | bit4 cooldown_any
                            #    [10:5] int_alive | [16:11] cooldown | [22:17] sw
    .equ REG_THX,    0x08   # R: threat X,  Q10.6 signed
    .equ REG_THY,    0x0C   # R: threat Y,  Q10.6 signed
    .equ REG_TVX,    0x10   # R: threat VX, Q10.6 signed
    .equ REG_TVY,    0x14   # R: threat VY, Q10.6 signed
    .equ REG_CMDVX,  0x18   # W: interceptor launch VX (hw clamps to +-384)
    .equ REG_CMDVY,  0x1C   # W: interceptor launch VY
    .equ REG_FRAME,  0x20   # R: 60 Hz frame counter
    .equ REG_UART,   0x2C   # W: UART TX byte (auto-start); R: bit0 = busy

# ---- STATUS bit masks -------------------------------------------------------
    .equ ST_ALIVE,   1      # thr_alive
    .equ ST_HIT,     4      # interception happened (latched until ack)
    .equ ST_MISS,    8      # dome/turret breach     (latched until ack)

# ---- Physics / geometry constants (mirror rtl/turret_config.vh + obj_engine.v)
    .equ GRAVITY,       4        # Q10.6  (0.0625 px/frame^2)
    .equ BASE_Y_FP,     29696    # 464 << 6, turret launch height
    .equ MAX_VX_FP,     384      # hardware cmd_vx clamp (+-6 px/frame)
    .equ GROUND_PX,     472      # ground line
    .equ BREACH_PX,     456      # turret self-defense trigger height
    .equ BAND_LO_FP,    8960     # 140 << 6, intercept altitude window low
    .equ BAND_HI_FP,    15040    # 235 << 6, intercept altitude window high
    .equ TAU_MIN,       18       # time-of-flight search range, frames
    .equ TAU_MAX,       64
    .equ ELLIPSE_BOUND, 25603600 # dome ellipse metric bound (obj_engine.v)
    .equ MAX_SIM_STEPS, 100      # forward-simulation cap (safety)

# ---- Register allocation ----------------------------------------------------
#   s0  = MMIO base (0x8000_0000)
#   s1  = latest STATUS snapshot
#   s2  = threat X    snapshot (Q10.6)
#   s3  = threat Y    snapshot (Q10.6)
#   s4  = threat VX   snapshot (Q10.6)
#   s5  = threat VY   snapshot (Q10.6)
#   s6  = frame counter snapshot (coherence check)
#   s7  = best penalty         (solver)
#   s8  = best turret index    (solver, -1 = none)
#   s9  = best tau             (solver)
#   s10 = best cmd_vx          (solver)
#   s11 = best cmd_vy          (solver)
#   a0-a5, t0-t6 = scratch.  No nested jal calls -> ra never needs saving.

