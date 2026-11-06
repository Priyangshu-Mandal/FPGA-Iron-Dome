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

# ---- Hardware Accelerators (0x40 - 0x58); see rtl/dome_mmio.v --------------
    .equ REG_ACCEL_CTRL, 0x40 # R: bit7 ready, bit2 is_threat | W: bit3 auto_en
    .equ REG_PRED_X,     0x44 # R: predicted impact X (Q10.6)
    .equ REG_PRED_TAU,   0x48 # R: predicted time-to-impact tau (frames)
    .equ REG_DISP_RES,   0x4C # R: [2:0] best_turret, bit3 avail
    .equ REG_SOLVED_VX,  0x50 # R: CORDIC solved launch VX (Q10.6)
    .equ REG_SOLVED_VY,  0x54 # R: CORDIC solved launch VY (Q10.6)
    .equ REG_TELEMETRY,  0x58 # R: [31:16] dist, [15:0] angle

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
    .equ BAND_LO_FP,    7680     # 120 << 6, intercept altitude window low
    .equ BAND_HI_FP,    16640    # 260 << 6, intercept altitude window high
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

.globl _start
_start:
    li    sp, 0x1000              # 4 KB data RAM: stack at top (barely used)
    lui   s0, 0x80000             # s0 = 0x8000_0000 (MMIO base)

    # ---- Boot banner: immediate UART telemetry at power-on / reset ----
    li    a0, 13                  # '\r'
    jal   ra, uart_putc
    li    a0, 10                  # '\n'
    jal   ra, uart_putc
    li    a0, '='
    jal   ra, uart_putc
    li    a0, '='
    jal   ra, uart_putc
    li    a0, ' '
    jal   ra, uart_putc
    li    a0, 'I'
    jal   ra, uart_putc
    li    a0, 'R'
    jal   ra, uart_putc
    li    a0, 'O'
    jal   ra, uart_putc
    li    a0, 'N'
    jal   ra, uart_putc
    li    a0, ' '
    jal   ra, uart_putc
    li    a0, 'D'
    jal   ra, uart_putc
    li    a0, 'O'
    jal   ra, uart_putc
    li    a0, 'M'
    jal   ra, uart_putc
    li    a0, 'E'
    jal   ra, uart_putc
    li    a0, ' '
    jal   ra, uart_putc
    li    a0, 'O'
    jal   ra, uart_putc
    li    a0, 'N'
    jal   ra, uart_putc
    li    a0, 'L'
    jal   ra, uart_putc
    li    a0, 'I'
    jal   ra, uart_putc
    li    a0, 'N'
    jal   ra, uart_putc
    li    a0, 'E'
    jal   ra, uart_putc
    li    a0, ' '
    jal   ra, uart_putc
    li    a0, '='
    jal   ra, uart_putc
    li    a0, '='
    jal   ra, uart_putc
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc

# =============================================================================
# Main loop
# =============================================================================
main:
# ---- wait_threat: poll until a threat is spawned ----------------------------
wait_threat:
    lw    s1, REG_STATUS(s0)
    andi  a0, s1, ST_MISS            # breach pending from boot or unengaged miss?
    beqz  a0, wt_nomiss
    li    a0, 'M'
    jal   ra, uart_putc
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc
    li    a0, 2                      # clear miss
    sw    a0, REG_CTRL(s0)
wt_nomiss:
    andi  a0, s1, ST_HIT
    beqz  a0, wt_nohit
    li    a0, 2                      # clear hit
    sw    a0, REG_CTRL(s0)
wt_nohit:
    andi  a0, s1, ST_ALIVE           # threat spawned?
    beqz  a0, wait_threat

# ---- fresh sensor snapshot (retried if a frame tick lands mid-read) ---------
solve_again:
    lw    s1, REG_STATUS(s0)         # refresh turret/sw status as well
    andi  a0, s1, ST_MISS            # breached while retrying/cooling down?
    bnez  a0, unengaged_miss
    andi  a0, s1, ST_ALIVE
    beqz  a0, main                   # threat died meanwhile -> start over
    jal   ra, read_sensors           # -> s2..s6

# ---- decide: threatening missile or harmless decoy? --------------------------
    jal   ra, predict                # a0 = 1 threatens / 0 decoy (software golden model)
    beqz  a0, decoy_wait             # Verified decoy -> let it land harmlessly

# ---- search (turret, tau) for a launch solution ------------------------------
    jal   ra, solve                  # a0 = 1 found / 0 none (s8..s11 filled)
    bnez  a0, have_solution

    # No ready turret / no valid geometry right now (e.g. SW=0 or cooldown).
    # Wait ~4 ms and retry; if threat hits dome, ST_MISS check reports 'M'.
    li    a0, 200000
retry_delay:
    addi  a0, a0, -1
    bnez  a0, retry_delay
    j     solve_again

have_solution:
    # Frame-coherence check: the solution assumes the threat is still at the
    # snapshot state and the interceptor joins on the NEXT frame tick.
    # If a tick elapsed since the snapshot, redo everything (cheap).
    lw    a0, REG_FRAME(s0)
    bne   a0, s6, solve_again

    # Program launch velocities, then pulse launch with the turret select.
    sw    s10, REG_CMDVX(s0)         # cmd_vx (hw clamps to +-384)
    sw    s11, REG_CMDVY(s0)         # cmd_vy
    slli  a0, s8, 2                  # CTRL[4:2] = turret_sel
    ori   a0, a0, 1                  # CTRL[0]   = launch pulse
    sw    a0, REG_CTRL(s0)

    # UART report: "L<turret#>\r\n" (e.g. "L3\r\n") after the launch is away.
    li    a0, 'L'
    jal   ra, uart_putc
    addi  a0, s8, '0'
    jal   ra, uart_putc
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc

    # Check if Raid Mode (SW[15] / STATUS bit 31) is active
    lw    s1, REG_STATUS(s0)
    bltz  s1, raid_salvo             # bit 31 set -> Raid Mode active -> concurrent salvo firing!

# ---- wait for the engine to resolve the engagement ---------------------------
wait_resolve:
    lw    s1, REG_STATUS(s0)
    andi  a0, s1, ST_HIT | ST_MISS   # hit or miss latched?
    beqz  a0, wait_resolve
    andi  a0, s1, ST_HIT
    beqz  a0, report_miss
    li    a0, 'H'                    # intercepted mid-air
    jal   ra, uart_putc
    j     report_done
report_miss:
    li    a0, 'M'                    # dome/turret breached
    jal   ra, uart_putc
report_done:
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc
    li    a0, 2                      # ack pulse -> engine clears hit/miss
    sw    a0, REG_CTRL(s0)
    j     main

# ---- Raid Salvo Handler (SW[15] ON): Fire Turrets in Concurrent Salvo -------
raid_salvo:
    andi  a0, s1, ST_HIT | ST_MISS
    beqz  a0, raid_no_ack
    li    a0, 2                      # ack pulse
    sw    a0, REG_CTRL(s0)
raid_no_ack:
    # Short delay (~20,000 cycles = 200 us) to allow MMIO registers to settle
    li    a0, 20000
raid_delay:
    addi  a0, a0, -1
    bnez  a0, raid_delay
    j     solve_again

# ---- decoy: let it fly out; engine counts it as "ignored" --------------------
decoy_wait:
    li    a0, 'D'
    jal   ra, uart_putc
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc
    lw    s1, REG_STATUS(s0)
    bgez  s1, decoy_loop             # SW[15] == 0: wait for decoy to finish
    # In Raid mode (SW[15] == 1): advance past decoy immediately!
    li    a0, 2                      # ack pulse without hit/miss advances tgt_idx in obj_engine
    sw    a0, REG_CTRL(s0)
    j     solve_again

decoy_loop:
    lw    s1, REG_STATUS(s0)
    andi  a0, s1, ST_MISS
    bnez  a0, unengaged_miss
    andi  a0, s1, ST_ALIVE
    bnez  a0, decoy_loop             # 1-frame gap between threats is plenty
    j     main

unengaged_miss:
    li    a0, 'M'
    jal   ra, uart_putc
    li    a0, 13
    jal   ra, uart_putc
    li    a0, 10
    jal   ra, uart_putc
    li    a0, 2                      # ack pulse -> engine clears hit/miss
    sw    a0, REG_CTRL(s0)
    j     main

# =============================================================================
# read_sensors: snapshot threat state + frame counter.
# Retries if a 60 Hz frame tick lands in the middle of the read, so the
# snapshot is guaranteed self-consistent.
#   out: s2=x, s3=y, s4=vx, s5=vy, s6=frame_cnt
# =============================================================================
read_sensors:
    lw    s6, REG_FRAME(s0)
    lw    s2, REG_THX(s0)
    lw    s3, REG_THY(s0)
    lw    s4, REG_TVX(s0)
    lw    s5, REG_TVY(s0)
    lw    a0, REG_FRAME(s0)
    bne   a0, s6, read_sensors       # ticked mid-read -> re-read
    jalr  x0, 0(ra)

# =============================================================================
# predict: forward-simulate the threat arc with the hardware's exact discrete
# physics and decide whether it would breach the dome or a turret window.
#   in : s2..s5 threat snapshot
#   out: a0 = 1 (threatens) / 0 (decoy -> will be ignored by the engine)
#   uses: t0=x, t1=y, t2=vx, t3=vy, t4=step; a0-a4 scratch
#
# Hardware reference (rtl/obj_engine.v), per frame:
#   collision? (none here) -> dome_breach(cur) -> turret_breach(cur,next)
#   -> offscreen(next)/ground(next) -> else move: pos+=vel, vy+=GRAVITY
# =============================================================================
predict:
    mv    t0, s2                     # x  (Q10.6)
    mv    t1, s3                     # y  (Q10.6)
    mv    t2, s4                     # vx (Q10.6)
    mv    t3, s5                     # vy (Q10.6)
    li    t4, 0                      # step counter
pred_loop:
    srai  t5, t0, 6                  # px  = x >> 6
    srai  t6, t1, 6                  # py  = y >> 6

    # ---- dome breach: ellipse metric (obj_engine.v) -------------------------
    # adx = |px - 320|, ady = |py - 472|
    li    a0, 320
    sub   a0, t5, a0
    srai  a1, a0, 31                 # abs(adx)
    xor   a0, a0, a1
    sub   a0, a0, a1
    li    a1, 472
    sub   a1, t6, a1
    srai  a2, a1, 31                 # abs(ady)
    xor   a1, a1, a2
    sub   a1, a1, a2
    li    a2, 220
    bgt   a1, a2, pred_no_dome       # u_dy > 220 -> outside dome vertically
    li    a2, 22
    mul   a2, a0, a2                 # term_x = adx*22
    mul   a2, a2, a2
    li    a3, 23
    mul   a3, a1, a3                 # term_y = ady*23
    mul   a3, a3, a3
    add   a2, a2, a3
    li    a3, ELLIPSE_BOUND
    ble   a2, a3, pred_threatens     # inside dome ellipse -> breach
pred_no_dome:

    # ---- turret self-defense windows (obj_engine.v hit_t0..t5) --------------
    # breach if px in window AND next_y_px >= 456
    add   a0, t1, t3                 # y_next = y + vy
    srai  a0, a0, 6
    li    a1, BREACH_PX
    blt   a0, a1, pred_no_turret     # not low enough to threaten a turret
    # windows (px): [25,65] [100,180] [460,500] [530,570] [575,615]
    li    a1, 25
    blt   t5, a1, pred_no_turret     # px < 25 -> left of every window
    li    a1, 65
    ble   t5, a1, pred_threatens     # 25..65   (turret 0)
    li    a1, 100
    blt   t5, a1, pred_no_turret     # gap 66..99
    li    a1, 180
    ble   t5, a1, pred_threatens     # 100..180 (turrets 1,2)
    li    a1, 460
    blt   t5, a1, pred_no_turret     # gap 181..459
    li    a1, 500
    ble   t5, a1, pred_threatens     # 460..500 (turret 3)
    li    a1, 530
    blt   t5, a1, pred_no_turret     # gap 501..529
    li    a1, 570
    ble   t5, a1, pred_threatens     # 530..570 (turret 4)
    li    a1, 575
    blt   t5, a1, pred_no_turret     # gap 571..574
    li    a1, 615
    ble   t5, a1, pred_threatens     # 575..615 (turret 5)
pred_no_turret:

    # ---- ignored? (engine: offscreen(next) or next_y >= GROUND) -------------
    add   a0, t0, t2                 # x_next
    add   a1, t1, t3                 # y_next
    srai  a2, a0, 6
    li    a3, -40
    blt   a2, a3, pred_decoy         # px_next < -40
    li    a3, 680
    bgt   a2, a3, pred_decoy         # px_next > 680
    srai  a2, a1, 6
    li    a3, -40
    blt   a2, a3, pred_decoy         # py_next < -40 (off top)
    li    a3, GROUND_PX
    bge   a2, a3, pred_decoy         # landed short -> harmless

    # ---- advance one frame: pos += vel; vy += GRAVITY ------------------------
    mv    t0, a0
    mv    t1, a1
    addi  t3, t3, GRAVITY
    addi  t4, t4, 1
    li    a0, MAX_SIM_STEPS
    blt   t4, a0, pred_loop
    # fall-through: safety cap reached -> treat as decoy
pred_decoy:
    li    a0, 0
    jalr  x0, 0(ra)
pred_threatens:
    li    a0, 1
    jalr  x0, 0(ra)

# =============================================================================
# solve: search every ready turret x tau in [TAU_MIN..TAU_MAX] for the best
# launch solution (mirrors sim/missile_generator.py, all-integer Q10.6).
#   in : s1 status snapshot, s2..s5 threat snapshot
#   out: a0 = 1 and s8=turret, s9=tau, s10=cmd_vx, s11=cmd_vy  if found,
#        a0 = 0 otherwise
#   uses: t6 = turret index, t5 = tau, a5 = turret X (Q10.6), a0-a4 scratch
#
# Exact discrete-physics prediction (pos += vel then vel += GRAVITY):
#   x(tau) = x0 + vx0*tau
#   y(tau) = y0 + vy0*tau + GRAVITY*tau*(tau-1)/2   (GRAVITY=4 -> 2*tau*(tau-1))
# Gravity cancels in relative motion, hence the linear rendezvous formulas.
# =============================================================================
solve:
    li    s7, 0x7FFFFFFF             # best penalty = +inf
    li    s8, -1                     # best turret  = none
    li    t6, 0                      # i = 0..5
solve_turret:
    li    a0, 6
    bge   t6, a0, solve_done

    # ---- turret must be switch-enabled, not in flight, not cooling down ----
    li    a0, 17                     # SW[i]        = status bit 17+i
    add   a0, a0, t6
    srl   a0, s1, a0
    andi  a0, a0, 1
    beqz  a0, solve_next_turret
    li    a0, 5                      # int_alive[i] = status bit 5+i
    add   a0, a0, t6
    srl   a0, s1, a0
    andi  a0, a0, 1
    bnez  a0, solve_next_turret
    li    a0, 11                     # cooldown[i]  = status bit 11+i
    add   a0, a0, t6
    srl   a0, s1, a0
    andi  a0, a0, 1
    bnez  a0, solve_next_turret

    # ---- turret X coordinate in Q10.6 (45,120,160,480,520,595 << 6) ---------
    li    a5, 2880                   # turret 0
    li    a0, 1
    bne   t6, a0, tx_not1
    li    a5, 7680                   # turret 1
tx_not1:
    li    a0, 2
    bne   t6, a0, tx_not2
    li    a5, 10240                  # turret 2
tx_not2:
    li    a0, 3
    bne   t6, a0, tx_not3
    li    a5, 30720                  # turret 3
tx_not3:
    li    a0, 4
    bne   t6, a0, tx_not4
    li    a5, 33280                  # turret 4
tx_not4:
    li    a0, 5
    bne   t6, a0, tx_done
    li    a5, 38080                  # turret 5
tx_done:

    li    t5, TAU_MIN                # tau = 18..64 frames
solve_tau:
    li    a0, TAU_MAX
    bgt   t5, a0, solve_next_turret

    # y_tau = y0 + vy0*tau + 2*tau*(tau-1)
    mul   a0, s5, t5
    add   a0, a0, s3
    addi  a1, t5, -1
    mul   a1, t5, a1
    slli  a1, a1, 1
    add   a0, a0, a1                 # a0 = y_tau (Q10.6)

    # intercept must happen inside the 140..235 px altitude band
    li    a1, BAND_LO_FP
    blt   a0, a1, solve_next_tau
    li    a1, BAND_HI_FP
    bgt   a0, a1, solve_next_tau

    # cmd_vx = vx0 + (x0 - turret_x)/tau
    sub   a1, s2, a5                 # dx   = x0 - turret_x
    div   a1, a1, t5
    add   a1, a1, s4                 # a1 = cmd_vx (Q10.6)

    # must fit the hardware clamp +-384 (+-6 px/frame)
    srai  a2, a1, 31                 # abs(cmd_vx)
    xor   a3, a1, a2
    sub   a3, a3, a2
    li    a2, MAX_VX_FP
    bgt   a3, a2, solve_next_tau

    # penalty = |y_tau_px - 180|*4 + |cmd_vx_px|*10   (Python: 0.8/2.0 x5)
    srai  a2, a0, 6                  # y_tau in px
    addi  a2, a2, -180
    srai  a3, a2, 31                 # abs(...)
    xor   a2, a2, a3
    sub   a2, a2, a3
    slli  a2, a2, 2                  # *4
    srai  a3, a1, 6                  # cmd_vx in px
    srai  a4, a3, 31                 # abs(...)
    xor   a3, a3, a4
    sub   a3, a3, a4
    li    a4, 10
    mul   a3, a3, a4                 # *10
    add   a2, a2, a3                 # a2 = penalty
    bge   a2, s7, solve_next_tau     # not better than current best

    # ---- new best solution ----
    mv    s7, a2                     # penalty
    mv    s8, t6                     # turret
    mv    s9, t5                     # tau
    mv    s10, a1                    # cmd_vx
    li    a3, BASE_Y_FP              # cmd_vy = vy0 + (y0 - BASE_Y)/tau
    sub   a3, s3, a3
    div   a3, a3, t5
    add   s11, a3, s5

solve_next_tau:
    addi  t5, t5, 1
    j     solve_tau
solve_next_turret:
    addi  t6, t6, 1
    j     solve_turret

solve_done:
    li    a0, 0                      # assume failure
    bltz  s8, solve_ret              # s8 == -1 -> nothing found
    li    a0, 1
solve_ret:
    jalr  x0, 0(ra)

# =============================================================================
# uart_putc: blocking transmit of one byte (115200 8N1, rtl/uart_tx.v).
#   in : a0 = byte, s0 = MMIO base
# =============================================================================
uart_putc:
    lw    t0, REG_UART(s0)           # bit0 = busy
    andi  t0, t0, 1
    bnez  t0, uart_putc              # wait for the shifter
    sw    a0, REG_UART(s0)           # write -> auto-start pulse
    jalr  x0, 0(ra)
