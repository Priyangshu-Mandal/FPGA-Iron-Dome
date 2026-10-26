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

                    elif token == "H":
                        # Hit event from FPGA
                        kills += 1
                        log_event("FPGA -> INTERCEPT HIT (MID-AIR)", "1;32")
                        if threat:
                            explosions.append({"x": threat["x"], "y": threat["y"], "age": 0})
                            threat["alive"] = False
                        else:
                            explosions.append({"x": 320.0, "y": 180.0, "age": 0})
                        interceptors.clear()

                    elif token == "M":
                        # Miss event from FPGA
                        misses += 1
                        log_event("FPGA -> DOME / TURRET BREACH (MISS)", "1;31")
                        if threat:
                            threat["alive"] = False
                        interceptors.clear()

                    elif token == "D":
                        # Decoy event from FPGA
                        decoys += 1
                        log_event("FPGA -> DECOY HARMLESS / IGNORED", "1;34")
                        if threat:
                            threat["is_decoy"] = True

                    elif "IRON DOME ONLINE" in token or "==" in token:
                        log_event(f"FPGA REBOOT -> {token}", "1;36")
                        kills = 0
                        misses = 0
                        decoys = 0
                else:
                    line_buf += ch

            # 2. Synchronize on-screen threat representation
            if threat is None or not threat["alive"]:
                # When no threat on screen, spawn placeholder trajectory
                threat = {
                    "x": 200.0 + ((time.time() * 70) % 240),
                    "y": 10.0,
                    "vx": 0.5,
                    "vy": 3.0,
                    "alive": True,
                    "is_decoy": False
                }

            # Advance on-screen objects
            if threat and threat["alive"]:
                threat["x"] += threat["vx"]
                threat["y"] += threat["vy"]
                threat["vy"] += GRAVITY
                if threat["y"] >= GROUND_Y:
                    threat["alive"] = False

            for inc in interceptors:
                if inc["alive"]:
                    inc["x"] += inc["vx"]
                    inc["y"] += inc["vy"]
                    inc["vy"] += GRAVITY
                    if inc["y"] <= 20 or inc["y"] >= GROUND_Y:
                        inc["alive"] = False

            for exp in explosions:
                exp["age"] += 1
            explosions = [e for e in explosions if e["age"] < 8]
            interceptors = [i for i in interceptors if i["alive"]]

            # 3. Render 80x24 ANSI Screen
            buf = [[" " for _ in range(vw)] for _ in range(vh)]

            # Draw Ground
            for c in range(vw):
                buf[vh - 1][c] = "\033[32m═\033[0m"

            # Draw Dome Ellipse
            for r in range(9, vh - 1):
                py = r * (SCREEN_H / vh)
                for c in range(vw):
                    px = c * (SCREEN_W / vw)
                    u_dx = abs(px - 320.0)
                    u_dy = abs(py - GROUND_Y)
                    metric = (u_dx / 230.0)**2 + (u_dy / 220.0)**2
                    if 0.90 <= metric <= 1.08:
                        buf[r][c] = "\033[36m·\033[0m"

            # Draw Turrets at ground
            for t in TURRETS:
                col = t["col"]
                if 0 <= col < vw:
                    buf[vh - 1][col] = f"\033[1;33m{t['id']}\033[0m"

            # Draw Interceptors
            for inc in interceptors:
                if inc["alive"]:
                    col = int(inc["x"] * vw / SCREEN_W)
                    row = int(inc["y"] * vh / SCREEN_H)
                    if 0 <= col < vw and 0 <= row < vh - 1:
                        buf[row][col] = "\033[1;36m▲\033[0m"

            # Draw Threat
            if threat and threat["alive"]:
                col = int(threat["x"] * vw / SCREEN_W)
                row = int(threat["y"] * vh / SCREEN_H)
                if 0 <= col < vw and 0 <= row < vh - 1:
                    symbol = "\033[90mv\033[0m" if threat.get("is_decoy") else "\033[1;31m▼\033[0m"
                    buf[row][col] = symbol

            # Draw Explosions
            for exp in explosions:
                col = int(exp["x"] * vw / SCREEN_W)
                row = int(exp["y"] * vh / SCREEN_H)
                symbol = "\033[1;33m💥\033[0m" if exp["age"] < 4 else "\033[33m*\033[0m"
                if 0 <= col < vw and 0 <= row < vh - 1:
                    buf[row][col] = symbol

            # Compute Accuracy %
            total_dome = kills + misses
            acc = (kills * 100 // total_dome) if total_dome > 0 else 100

            # Header
            header = (
                f"\033[1;37;42m [{status_mode}] \033[0m"
                f" \033[1;32mKILLS: {kills:03d}\033[0m"
                f" | \033[1;31mMISS: {misses:02d}\033[0m"
                f" | \033[1;34mDECOY: {decoys:02d}\033[0m"
                f" | \033[1;33mACCURACY: {acc:3d}%\033[0m"
            )

            out = ["\033[H\033[2J", header + "\n"]
            for row in buf:
                out.append("".join(row) + "\n")
            out.append("\033[90m [Turrets: 0..5 at ground | ▼ Threat | ▲ Interceptor | 💥 Intercept | · Dome]\033[0m\n")
            out.append("\033[1;37m--- REAL-TIME FPGA TELEMETRY LOG ---\033[0m\n")
            for line in events_log[-3:]:
                out.append(line + "\n")

            sys.stdout.write("".join(out))
            sys.stdout.flush()
            time.sleep(0.033)

    except KeyboardInterrupt:
        pass
    finally:
        sys.stdout.write("\033[?25h\033[0m\n")
        sys.stdout.flush()
        if ser:
            ser.close()

if __name__ == "__main__":
    main()
