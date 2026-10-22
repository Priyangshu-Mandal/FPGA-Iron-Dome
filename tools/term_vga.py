#!/usr/bin/env python3
"""
Live Hardware Terminal VGA & Telemetry Monitor for RV32IM Iron Dome
Author: Hardware Lab / Antigravity

Reads real-time engagement telemetry from FPGA via /dev/ttyUSB1 (or specified port).
Renders live 30 FPS tactical dome radar, turrets, missiles, and hardware HUD.
"""
import sys
import time
import os
import glob

try:
    import serial
except ImportError:
    print("[ERROR] pyserial not found. Install via: pip install pyserial")
    sys.exit(1)

# Screen & physics dimensions
SCREEN_W = 640
SCREEN_H = 480
BASE_Y   = 464
GROUND_Y = 472
GRAVITY  = 0.0625

TURRETS = [
    {"id": 0, "x": 45,  "col": 6},
    {"id": 1, "x": 120, "col": 16},
    {"id": 2, "x": 160, "col": 21},
    {"id": 3, "x": 480, "col": 58},
    {"id": 4, "x": 520, "col": 63},
    {"id": 5, "x": 595, "col": 73},
]

def find_serial_port():
    if len(sys.argv) > 1 and sys.argv[1].startswith("/dev/"):
        return sys.argv[1]
    for candidate in ["/dev/ttyUSB1", "/dev/ttyUSB0"]:
        if os.path.exists(candidate):
            return candidate
    return None

def main():
    port = find_serial_port()
    ser = None
    if port:
        try:
            ser = serial.Serial(port, 115200, timeout=0.01)
            ser.reset_input_buffer()
        except Exception as e:
            print(f"\033[1;31m[ERROR] Cannot open {port}: {e}\033[0m")
            print("Make sure no other process (screen/picocom) is using the port.")
            sys.exit(1)
    else:
        print("\033[1;31m[ERROR] No FPGA serial port found (/dev/ttyUSB1 or /dev/ttyUSB0).\033[0m")
        print("Connect the Nexys A7 USB cable and try again.")
        sys.exit(1)

    vw = 80
    vh = 22

    kills = 0
    misses = 0
    decoys = 0
    threat = None
    interceptors = []
    explosions = []
    events_log = []
    line_buf = ""
    status_mode = f"LIVE FPGA [{port}]"

    def log_event(msg, color_code="37"):
        t_str = time.strftime("%H:%M:%S")
        events_log.append(f"\033[{color_code}m[{t_str}] {msg}\033[0m")
        if len(events_log) > 4:
            events_log.pop(0)

    log_event(f"Connected to FPGA at 115200 baud ({port})", "32")

    try:
        sys.stdout.write("\033[?25l")  # Hide cursor
        while True:
            # 1. Read UART stream from FPGA
            while ser.in_waiting:
                ch = ser.read().decode("ascii", errors="ignore")
                if ch in ("\r", "\n"):
                    token = line_buf.strip()
                    line_buf = ""
                    if not token:
                        continue
                    
                    if token.startswith("L"):
                        # Launch event from FPGA
                        t_id = token[1:] if len(token) > 1 else "?"
                        log_event(f"FPGA -> LAUNCH TURRET [{t_id}]", "1;33")
                        # Spawn on-screen visual interceptor from turret
                        try:
                            tid_int = int(t_id)
                            t_info = next((t for t in TURRETS if t["id"] == tid_int), TURRETS[0])
                        except ValueError:
                            t_info = TURRETS[0]
                        # Target coordinates
                        tx = threat["x"] if threat else 320.0
                        ty = 180.0
                        tau = 35.0
                        vx = (tx - t_info["x"]) / tau
                        vy = (ty - BASE_Y) / tau - (0.5 * GRAVITY * tau)
                        interceptors.append({
                            "x": float(t_info["x"]),
                            "y": float(BASE_Y),
                            "vx": vx,
                            "vy": vy,
                            "alive": True
                        })

