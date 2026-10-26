#!/usr/bin/env python3
"""
Missile Generator and Kinematic Intercept Solver
Hardware Lab Project: RV32IM Iron Dome System
Author: Hardware Lab / Antigravity
Seed: s = randomseed using the epoch time
"""
import time
import math

# s = randomseed using the epoch time
s = (int(time.time() * 1000) ^ int(time.time())) & 0xFFFFFFFF
if s == 0:
    s = 0xACE12025

print(f"[INIT] Missile generator initialized with epoch seed: s = 0x{s:08X} (Timestamp: {time.time():.3f}s)")

# 32-bit Fibonacci LFSR matching rtl/lfsr32.v (taps: 32, 22, 2, 1)
lfsr = s

def step_lfsr():
    global lfsr
    b31 = (lfsr >> 31) & 1
    b21 = (lfsr >> 21) & 1
    b1  = (lfsr >> 1)  & 1
    b0  = (lfsr >> 0)  & 1
    fb  = (b31 ^ b21 ^ b1 ^ b0) & 1
    lfsr = (((lfsr << 1) | fb) & 0xFFFFFFFF)
    return lfsr

SCREEN_W = 640
SCREEN_H = 480
BASE_Y   = 464
GROUND_Y = 472
GRAVITY  = 0.0625  # 4/64 px/frame^2 in Q10.6
MAX_VX   = 6.0     # 384/64 px/frame in Q10.6

TURRETS = [
    {"id": 0, "x": 45,  "sw": True},
    {"id": 1, "x": 120, "sw": True},
    {"id": 2, "x": 160, "sw": True},
    {"id": 3, "x": 480, "sw": True},
    {"id": 4, "x": 520, "sw": True},
    {"id": 5, "x": 595, "sw": True},
]

def spawn_threat():
    l = step_lfsr()
    profile = (l >> 28) & 0xF
    raw_vy_8 = (l >> 21) & 0xFF
    vy_t = (180 + raw_vy_8) / 64.0

    if profile in (0, 1, 2, 3):
        spawn_px = 240 + (l & 0x7F) + ((l >> 8) & 0xF)
        raw_vx_8 = (l >> 11) & 0xFF
        signed_vx_8 = (raw_vx_8 - 256) if raw_vx_8 >= 128 else raw_vx_8
        vx_t = (signed_vx_8 * 2) / 64.0
    elif profile in (4, 5, 6, 7):
        spawn_px = 120 + (l & 0x7F)
        raw_drift = (l >> 11) & 0x7F
        vx_t = (48 + raw_drift) / 64.0
    elif profile in (8, 9, 10, 11):
        spawn_px = 390 + (l & 0x7F)
        raw_drift = (l >> 11) & 0x7F
        vx_t = (-48 - raw_drift) / 64.0
    elif profile == 12:
        spawn_px = 105 + (l & 0x1F)
        raw = (l >> 12) & 0x3F
        signed_raw = (raw - 64) if raw >= 32 else raw
        vx_t = signed_raw / 64.0
    elif profile == 13:
        spawn_px = 505 + (l & 0x1F)
        raw = (l >> 12) & 0x3F
        signed_raw = (raw - 64) if raw >= 32 else raw
        vx_t = signed_raw / 64.0
    elif profile == 14:
        spawn_px = 30 + (l & 0x1F)
        vx_t = -2.0
    else:
        spawn_px = 560 + (l & 0x1F)
        vx_t = 2.0

    return {"x": float(spawn_px), "y": 0.0, "vx": float(vx_t), "vy": float(vy_t)}

def trajectory_threatens_dome(th):
    disc = (th["vy"] ** 2) + (2.0 * GRAVITY * (GROUND_Y - th["y"]))
    if disc < 0:
        return False
    t_gnd = (-th["vy"] + math.sqrt(disc)) / GRAVITY
    x_gnd = th["x"] + (th["vx"] * t_gnd)

    if 90 <= x_gnd <= 550:
        return True

    steps = min(60, math.ceil(t_gnd))
    dt = t_gnd / max(1, steps)
    for i in range(1, steps + 1):
        t = i * dt
        xt = th["x"] + (th["vx"] * t)
        yt = th["y"] + (th["vy"] * t) + (0.5 * GRAVITY * t * t)
        if 252 <= yt <= GROUND_Y:
            u_dx = abs(xt - 320.0)
            u_dy = abs(yt - GROUND_Y)
            if (u_dx / 230.0)**2 + (u_dy / 220.0)**2 <= 1.0:
                return True
    return False

def solve_kinematic_intercept(th, active_turrets):
    """
    Pure Kinematic Intercept Solver.
    Uses ONLY observed sensor inputs: th[x], th[y], th[vx], th[vy].
    Zero reverse-engineering of LFSR or attacker profile.
    Under identical downward gravity g, relative vertical acceleration is zero:
      cmd_vx = (th.x - T.x)/tau + th.vx
      cmd_vy = (th.y - BASE_Y)/tau + th.vy
    """
    best_sol = None
    min_penalty = 1e9

    for t in active_turrets:
        for tau in range(18, 65):
            y_th_tau = th["y"] + (th["vy"] * tau) + (0.5 * GRAVITY * tau * tau)
            if 140 <= y_th_tau <= 235:
                cmd_vx = ((th["x"] - t["x"]) / tau) + th["vx"]
                if abs(cmd_vx) <= MAX_VX:
                    penalty = abs(y_th_tau - 180) * 0.8 + abs(cmd_vx) * 2.0
                    if penalty < min_penalty:
                        min_penalty = penalty
                        cmd_vy = ((th["y"] - BASE_Y) / tau) + th["vy"]
                        best_sol = {
                            "turret_id": t["id"],
                            "turret_x": t["x"],
                            "tau": tau,
                            "cmd_vx": cmd_vx,
                            "cmd_vy": cmd_vy,
                            "x_int": th["x"] + (th["vx"] * tau),
                            "y_int": y_th_tau
                        }
    return best_sol

def simulate_interception(th, sol):
    tau = sol["tau"]
    # Propagate threat to tau
    x_th = th["x"] + th["vx"] * tau
    y_th = th["y"] + th["vy"] * tau + 0.5 * GRAVITY * tau * tau

    # Propagate interceptor to tau
    x_int = sol["turret_x"] + sol["cmd_vx"] * tau
    y_int = BASE_Y + sol["cmd_vy"] * tau + 0.5 * GRAVITY * tau * tau

    dx = abs(x_th - x_int)
    dy = abs(y_th - y_int)
    return dx, dy

def run_evaluation(num_missiles=100):
    print(f"\nEvaluating {num_missiles} threats with pure kinematic solver...")
    threats_on_dome = 0
    saves = 0
    misses = 0
    ignored = 0
    missiles_fired = 0

    for i in range(1, num_missiles + 1):
        th = spawn_threat()
        threatens = trajectory_threatens_dome(th)

        if not threatens:
            ignored += 1
            continue

        threats_on_dome += 1
        active = [t for t in TURRETS if t["sw"]]
        sol = solve_kinematic_intercept(th, active)

        if sol:
            missiles_fired += 1
            dx, dy = simulate_interception(th, sol)
            if dx < 12.0 and dy < 12.0:
                saves += 1
            else:
                misses += 1
        else:
            misses += 1

    accuracy = (saves / threats_on_dome * 100.0) if threats_on_dome > 0 else 100.0
    efficiency = (saves / missiles_fired * 100.0) if missiles_fired > 0 else 100.0

    print("=" * 60)
    print(f"EVALUATION RESULTS (Seed: 0x{s:08X}):")
    print(f"  Total Threats Generated:  {num_missiles}")
    print(f"  Threats Targeting Dome:   {threats_on_dome}")
    print(f"  Harmless Decoys Ignored:  {ignored}")
    print(f"  Interceptors Fired:       {missiles_fired}")
    print(f"  Threats Intercepted/Save: {saves}")
    print(f"  Dome Breaches/Misses:     {misses}")
    print(f"  Defense Accuracy:         {accuracy:.1f}%")
    print(f"  Ammo Efficiency:          {efficiency:.1f}% (One-shot, one-kill)")
    print(f"  Total Conservation Sum:   {saves + misses + ignored} == {num_missiles}")
    print("=" * 60)

if __name__ == "__main__":
    run_evaluation(100)
