# VGA Subsystem & Real-Time Beam-Racing Graphics Architecture

## 1. Overview & Architectural Philosophy

The Iron Dome FPGA graphics pipeline renders a dynamic 640x480 @ 60 Hz visual battle simulator directly to a standard VGA monitor via a 14-pin resistor-ladder DAC on the Digilent Nexys A7-100T.

Rather than utilizing an expensive external DDR RAM or consuming limited internal Block RAM (BRAM) for a 640x480 framebuffer ($640 \times 480 \times 12\text{ bits} \approx 450\text{ KB}$), the architecture employs a **pure zero-framebuffer "beam-racing" procedural rendering engine**.

The beam-racing pipeline calculates the exact RGB color of each pixel **on-the-fly in real time** as the CRT electron beam (raster scan) sweeps across the display screen at a 25.175 MHz pixel clock rate.

```
       +--------------------+      +--------------------+
       |  100 MHz Oscillator| ---> | vga_timing (div=4) | 
       +--------------------+      +--------------------+
                                             |
                   hc[9:0], vc[9:0], hs, vs, de, frame_tick
                                             |
                                             v
+-------------------+              +--------------------+      12-bit RGB      +-------------------+
|  obj_engine (Q10.6| -----------> |   renderer.v       | -------------------> | Nexys A7 VGA Port |
|  Physics & Hits)  |  (Positions) | (Beam-Racing Mux)  | (Registered Outputs) | (4R, 4G, 4B, H, V)|
+-------------------+              +--------------------+                      +-------------------+
```

---

## 2. Standard VESA 640x480 @ 60 Hz Timing Specifications

The timing generator (`rtl/vga_timing.v`) receives the board's master 100 MHz clock and divides it by 4 to generate a synchronous 25.0 MHz pixel enable strobe (`pix_en`).

### Horizontal Timing (Line Scan)
* **Active Display:** 640 pixels (`hc`: 0 to 639)
* **Front Porch:** 16 pixels (`hc`: 640 to 655)
* **H-Sync Pulse (Active Low):** 96 pixels (`hc`: 656 to 751)
* **Back Porch:** 48 pixels (`hc`: 752 to 799)
* **Total Line Period:** 800 pixel clocks ($32.0\ \mu\text{s}$) $\rightarrow f_H = 31.25\text{ kHz}$

### Vertical Timing (Frame Refresh)
* **Active Display:** 480 scanlines (`vc`: 0 to 479)
* **Front Porch:** 10 scanlines (`vc`: 480 to 489)
* **V-Sync Pulse (Active Low):** 2 scanlines (`vc`: 490 to 491)
* **Back Porch:** 33 scanlines (`vc`: 492 to 524)
* **Total Frame Period:** 525 scanlines ($16.80\text{ ms}$) $\rightarrow f_V = 59.52\text{ Hz} \approx 60\text{ Hz}$

---

## 3. 12-Bit RGB Color Palette & Layer Priority Hierarchy

The renderer evaluates pixel geometry using a strict **beam-racing priority multiplexer tree**. Layer priorities are enforced combinationally on every clock edge to prevent visual artifacts:

| Priority | Layer Element | 12-bit Hex Code | Color Description | Geometric Condition |
| :---: | :--- | :---: | :--- | :--- |
| **1 (Highest)**| Threat Missile | `12'hF22` | Bright Red | $\vert x - X_{\text{thr}}\vert \le 8$ and $\vert y - Y_{\text{thr}}\vert \le 8$ |
| **2** | Interceptor Missiles (0–5) | `12'h2FF` | High-Vis Cyan | $\vert x - X_{\text{int\_i}}\vert \le 4$ and $\vert y - Y_{\text{int\_i}}\vert \le 4$ |
| **3** | Active Turrets (SW Enabled) | `12'hFE2` | Amber Orange | Turret footprint base $\cap\ \text{sw}[i] == 1$ |
| **4** | Offline Turrets (SW Disabled)| `12'h444` | Dim Slate Gray | Turret footprint base $\cap\ \text{sw}[i] == 0$ |
| **5** | City Skyline Buildings | `12'h677` | Industrial Slate | Center baseline ($x \in [284, 356]$, $y \in [440, 472]$) |
| **6** | Ground Baseline | `12'h2A2` | Grass Green | Scanline $y \ge 472$ |
| **7** | Energy Shield Dome Perimeter | `12'h124` | Faint Royal Blue | Mathematical ellipse $(\frac{x-320}{a})^2 + (\frac{y-472}{b})^2 \le 1$ |
| **8 (Lowest)** | Night Sky Background | `12'h012` | Deep Navy Black | Default background |

---

## 4. 6-Turret Fixed-Point Screen Coordinate Mapping

The 6 defensive batteries are positioned across the screen bottom ($Y = 464\text{ px}$) to provide complete defense coverage of the city skyline:

| Turret Index | Switch Mapping | Pixel X | Fixed-Point Q10.6 X | Defensive Coverage Sector |
| :---: | :---: | :---: | :---: | :--- |
| **Turret 0** | `SW[0]` | 45 px | `17'd2880` | Far-Left Coastal Flank (X: 0 to 120) |
| **Turret 1** | `SW[1]` | 120 px | `17'd7680` | Mid-Left Approach Sector (X: 80 to 200) |
| **Turret 2** | `SW[2]` | 160 px | `17'd10240` | Outer-Left Dome Perimeter (X: 140 to 280) |
| **Turret 3** | `SW[3]` | 480 px | `17'd30720` | Outer-Right Dome Perimeter (X: 360 to 500) |
| **Turret 4** | `SW[4]` | 520 px | `17'd33280` | Mid-Right Approach Sector (X: 440 to 560) |
| **Turret 5** | `SW[5]` | 595 px | `17'd38080` | Far-Right Desert Flank (X: 520 to 640) |

---

## 5. Axis-Aligned Bounding Box (AABB) Collision Detection

Hit detection is evaluated at the end of every frame (`frame_tick` at $vc = 480$):
$$\Delta X = \vert X_{\text{threat}} - X_{\text{interceptor\_i}}\vert$$
$$\Delta Y = \vert Y_{\text{threat}} - Y_{\text{interceptor\_i}}\vert$$

$$\text{Hit Condition} = (\Delta X < 12\text{ pixels}) \land (\Delta Y < 12\text{ pixels}) \land \text{thr\_alive} \land \text{int\_alive}[i]$$

When a collision is detected:
1. `hit` output pulses high for 1 clock cycle.
2. The hardware `score` counter increments by 1.
3. The intercepted threat's `thr_alive` flag deasserts.
4. The interceptor missile's `int_alive[i]` flag deasserts.
5. The CPU can acknowledge the hit via MMIO status register `0x80000030`.