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

