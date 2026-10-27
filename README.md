# Iron Dome Defense System on FPGA (RV32IM SoC)

**Course Project | Group 4**  
**Target Board:** Digilent Nexys A7-100T (Xilinx Artix-7 `xc7a100tcsg324-1`)  
**Current Status:** Full System Integration & Hardware Verification Complete (100 MHz Timing Met, FPGA Bitstream Ready)

---

## Project Overview

This project is an FPGA implementation of an autonomous missile defense system inspired by the Iron Dome, written in synthesizable Verilog for the Digilent Nexys A7-100T board.

Instead of running the simulation on a PC or using an off-the-shelf microcontroller, we built a custom 32-bit RISC-V processor from scratch (RV32I base integer instruction set with RV32M hardware multiply/divide extensions). The CPU runs bare-metal tracking algorithms in assembly and interfaces with custom hardware peripherals over a memory-mapped I/O (MMIO) crossbar:

1. **Threat Tracking Engine:** Tracks up to 6 simultaneous parabolic rockets spawned using a 32-bit Galois LFSR.
2. **Defensive Turret Controller:** Computes lead intercept angles and launches counter-missiles from 6 ground batteries.
3. **Hardware Physics & Collision Unit:** Computes Newtonian kinematics (gravity, position, velocity in Q10.6 fixed-point) once per frame and checks for missile interceptions using Axis-Aligned Bounding Box (AABB) hit detection.
4. **Direct Beam-Racing VGA Compositor:** Drives a real-time 640x480 @ 60 Hz color display directly to a monitor without requiring an off-chip SDRAM or on-chip framebuffer.
5. **On-Board Diagnostics:** Multiplexed 8-digit 7-segment display (upper 4 digits show active threats in the air, lower 4 show confirmed score), 16 status LEDs, slide switches, and 115,200 baud UART telemetry.

---

## Key Hardware Design Decisions

### 1. Hardware RV32M Extension vs Software Emulation
Calculating lead interception points requires solving quadratic ballistic trajectories ($y = v_y t - \frac{1}{2} g t^2$) for up to 6 targets at 60 frames per second.
- In pure RV32I software emulation, a 32-bit multiplication takes around 120 clock cycles, and integer division takes around 850 clock cycles. With multiple targets, software math routines easily blow past the frame budget.
- By adding dedicated execution hardware (`rv32m_mul` pipelined into Artix-7 DSP48E1 slices taking 3 cycles, and `rv32m_div` using a 33-cycle state machine), the processor evaluates lead intercept solutions in a fraction of the time, leaving plenty of CPU headroom for turret allocation and radar scans.

### 2. Direct Beam-Racing VGA vs Framebuffer
A standard 640x480 12-bit RGB display needs:
$$640 \times 480 \times 12\text{ bits} \approx 3.68\text{ Mbits}$$
The Artix-7 XC7A100T chip has 4.86 Mbits of Block RAM. Allocating 3.68 Mbits to a video frame buffer would consume roughly 75% of total on-chip RAM, leaving almost nothing for CPU code and data memory.

Instead, we implemented a **beam-racing renderer**. As the raster beam scans across the screen, combinational logic evaluates whether $(x, y)$ falls inside a sprite (missile delta heads, turret domes, city skyline, smoke trails, or explosion radii) and picks the pixel color on the fly. This requires zero video RAM.

---

## Memory Map

Memory transactions are decoded based on address bit 31:
- `0x00000000 - 0x00003FFF` (16 KB): Dual-Port Block RAM (Instruction & Data Memory)
- `0x80000000 - 0x8000007F`: Memory-Mapped I/O Peripherals

| Base Address | Register Name | Access | Description |
| :--- | :--- | :---: | :--- |
| `0x80000000` | `RADAR_STATUS` | R | Number of active airborne threats (bits [2:0]) & radar lock flags |
| `0x80000004` | `THREAT_0_POS` | R | Threat 0 packed position (`{Y[15:0], X[15:0]}`) |
| `0x80000008` | `THREAT_0_VEL` | R | Threat 0 packed velocity (`{Vy[15:0], Vx[15:0]}`) |
| `0x80000020` | `TURRET_CTRL`  | W | Fire trigger bit `[0]`, Turret selection `[3:1]` (0 to 5) |
| `0x80000024` | `TURRET_CMD_V` | W | Commanded launch velocity `{Vy[15:0], Vx[15:0]}` (Q10.6 format) |
| `0x80000040` | `UART_TX_DATA` | W | Byte payload to transmit over 115,200 baud serial port |
| `0x80000044` | `UART_STATUS`  | R | Bit 0: UART TX busy flag |
| `0x80000060` | `GAME_STATS`   | R | Packed telemetry: `{miss_count[7:0], kill_score[7:0]}` |

---

## Team & Work Allocation

The design was partitioned into 5 independent subsystems so that each team member could implement and test their respective modules before top-level integration:

| Team Member | GitHub Handle | Primary Responsibilities |
| :--- | :--- | :--- |
| **Lakshya Maurya** | `LMaurya0` | **Hardware Multiplier (`rv32m_mul`):** 3-stage pipelined 32x32 multiplier targeting Artix-7 DSP48E1 slices (`MUL`, `MULH`, `MULHSU`, `MULHU`), multiplier testbench suite, and benchmark workloads. |
| **Priyangshu Mandal** | `Priyangshu-Mandal` | **Hardware Divider (`rv32m_div`) & SoC Integration:** 33-cycle non-restoring divider, dual-port BRAM model, 115200 baud UART transmitter, 7-segment display driver, and top-level SoC wiring. |
| **Krishiv Mishra** | `dimeflame` | **5-Stage CPU Pipeline Core:** Datapath stages (Fetch, Decode, Execute, Memory, Writeback), hazard detection unit (load-use stalls and branch flushes), forwarding network, and system-level testbench. |
| **Ritu Raj** | `Ritu-Raj-dev` | **VGA Graphics & Physics Engine:** 640x480@60Hz timing generator, beam-racing pixel compositor, Q10.6 kinematics physics, AABB bounding-box collision detection, and Nexys A7 pin constraints. |
| **Savan Kalaria** | `Sqv1nx` | **Threat Generation & Tracking Software:** 32-bit Galois LFSR threat generator, MMIO peripheral decoder, Python trajectory model (`missile_generator.py`), and bare-metal tracking assembly firmware. |

---

## Repository Structure

Current layout of the project codebase:

```
├── constraints/
│   └── nexys_a7_vga.xdc        # Nexys A7-100T pin constraints (clocks, VGA, reset, I/O)
├── docs/
│   ├── Block Diagram Report Guidelines.docx # Official evaluation system architecture report
│   ├── Project_Abstract_IronDome.docx
│   └── VGA_SUBSYSTEM.md        # 640x480 VESA timing & beam-racing notes
├── IronDome_Project/           # Vivado 2025.2 project directory & synthesis reports
│   ├── IronDome_Project.xpr    # Locked Vivado hardware project
│   ├── synth_timing.rpt        # 100 MHz timing closure sign-off report (+0.842 ns WNS)
│   └── synth_utilization.rpt   # Resource utilization report (798 LUTs, 9 DSPs, 8 BRAMs)
├── mem/                        # Memory initialization images
│   ├── dmem.hex                # Ballistic coefficients & trigonometric lookup tables
│   ├── imem.hex                # Compiled bare-metal radar tracking aim kernel
│   └── test_rv32im.hex         # Assembly verification test firmware
├── rtl/                        # Synthesizable Verilog sources
│   ├── pipeline_5stage/        # 5-stage CPU core modules & opcode definitions
│   │   ├── 01_fetch_stage.v    # Program counter & instruction fetch
│   │   ├── 02_if_id_reg.v      # IF/ID pipeline register
│   │   ├── 03_decode_stage.v   # Instruction decoder & 32x32 register file
│   │   ├── 04_id_ex_reg.v      # ID/EX pipeline register
│   │   ├── 05_execute_stage.v  # Integer ALU, branch evaluation, M-extension interface
│   │   ├── 06_ex_mem_reg.v     # EX/MEM pipeline register
│   │   ├── 07_memory_stage.v   # Load/store alignment & sign-extension
│   │   ├── 08_mem_wb_reg.v     # MEM/WB pipeline register
│   │   ├── 09_wb_stage.v       # Register writeback multiplexer
│   │   ├── 10_hazard_unit.v    # Forwarding multiplexers & stall/flush logic
│   │   ├── 11_pipeline_5stage.v# Full 5-stage structural core
│   │   ├── opcode.vh           # RISC-V base integer & M-extension opcodes
│   │   └── pipeline_m.v        # CPU core top wrapper with memory buses
│   ├── dome_mmio.v             # MMIO peripheral address decoder
│   ├── lfsr32.v                # 32-bit Galois pseudo-random number generator
│   ├── memory.v                # Dual-port Block RAM wrapper (IMEM + DMEM)
│   ├── obj_engine.v            # Fixed-point physics integrator & AABB collision
│   ├── renderer.v              # Beam-racing pixel priority compositor
│   ├── rv32im_iron_dome_top.v  # Top-level FPGA SoC integration
│   ├── rv32m_div.v             # 33-cycle Radix-2 iterative hardware divider
│   ├── rv32m_mul.v             # 3-stage pipelined DSP48 hardware multiplier
│   ├── sevseg_led_controller.v # 8-digit multiplexed 7-segment & LED driver
│   ├── turret_config.vh        # Hardware turret coordinates & ballistic parameters
│   ├── uart_tx.v               # 115200 baud serial telemetry transmitter
│   ├── vga_engine_top.v        # Graphics subsystem wrapper with clock divider
│   └── vga_timing.v            # 640x480@60Hz VESA sync generator
├── sim/                        # Python trajectory model & visualizer
│   ├── missile_generator.py    # Reference physics simulator & batch vector exporter
│   └── vid.html                # Canvas trajectory visualizer
├── sw/                         # Firmware sources & compiled binaries
│   ├── iron_dome_player.bin    # Assembled raw binary image
│   └── iron_dome_player.s      # Autonomous radar tracking & aim kernel
├── tb/                         # Verification testbenches
│   ├── tb_hazard_unit.v        # Dedicated hazard detection & forwarding testbench
│   ├── tb_obj_engine.v         # Physics kinematics & collision testbench
│   ├── tb_renderer.v           # Beam-racing pixel multiplexer testbench
│   ├── tb_rv32im_top_system.v  # Full closed-loop SoC system simulation
│   ├── tb_rv32m_div.v          # Divider testbench (1,250 automated tests)
│   ├── tb_rv32m_mul.v          # Multiplier testbench (corner cases & latency)
│   ├── tb_uart_tx.v            # UART frame & baud verification
│   └── tb_vga_timing.v         # VGA timing & sync pulse checker
├── tools/                      # Assembler & debug scripts
│   ├── rvasm.py                # Lightweight Python assembler for bare-metal kernels
│   └── term_vga.py             # Terminal-based ANSI 256-color visualizer
├── build_and_program.tcl       # Automated bitstream generation & FPGA programming script
├── imem.hex                    # Root instruction memory image for default simulator
├── load_project.tcl            # Vivado project GUI loader script
├── setup_project.tcl           # Automated Vivado project creation script
└── verify.tcl                  # Batch verification & regression script
```

---

## How to Build & Simulate

### Prerequisites
* **Synthesis & Implementation:** AMD/Xilinx Vivado (2022.x or later). Target part: `xc7a100tcsg324-1`.
* **Simulation:** Vivado Simulator (`xsim`) or Icarus Verilog (`iverilog`).
* **Python Tools (Optional):** Python 3.8+ (for trajectory simulator or assembler).

### 1. Automated System Regression (Vivado Batch Mode)
To run the full top-level regression verification in batch mode:
```bash
vivado -mode batch -source verify.tcl
```
This script sources `setup_project.tcl`, imports all RTL and memory images, runs behavioral simulation on `tb_rv32im_top_system`, verifies architectural register writebacks, and reports pass/fail status.

### 2. Creating the Vivado GUI Project
To generate the full Vivado project (`IronDome_Project.xpr`) with all source files, constraints, and simulation sets configured:
```bash
vivado -mode batch -source setup_project.tcl
```
To open the created project in the Vivado GUI:
```bash
vivado load_project.tcl
```

### 3. Command-Line Simulation with Vivado `xvlog`
To quickly compile and run the full top-level system simulation directly from terminal:
```bash
xvlog -sv rtl/pipeline_5stage/*.v rtl/*.v tb/tb_rv32im_top_system.v
xelab -top tb_rv32im_top_system -s sim_tb
xsim sim_tb -R
```

### 4. Automated Bitstream Generation & FPGA Programming (Nexys A7)
To run synthesis, implementation, generate the bitstream, and program the connected Nexys A7 FPGA over JTAG in one automated run:
```bash
vivado -mode batch -source build_and_program.tcl
```

---

## Project Status & Milestones

- [x] **Phase 1: Project Scaffolding & Specifications**
  - [x] Repository structure, opcode header definitions (`opcode.vh`), and `.gitignore`.
  - [x] Skeletons and module interfaces for multiplier, divider, and VGA timing.
- [x] **Phase 2: Subsystem Design & Unit Testbenches**
  - [x] Hardware multiplier (`rv32m_mul.v`) verified with DSP48 latency testbenches.
  - [x] Hardware divider (`rv32m_div.v`) verified against 1,250 pseudo-random test vectors.
  - [x] Individual 5-stage CPU pipeline stages implemented and tested.
  - [x] VGA timing generator and beam-racing renderer tested.
  - [x] Physics engine (`obj_engine.v`) with multi-turret trajectory integration.
- [x] **Phase 3: Hazard Interlocking, Peripherals & MMIO**
  - [x] Complete hazard detection unit (data forwarding, load-use stall, branch misprediction flush).
  - [x] Unified CPU core wrapper (`pipeline_m.v`).
  - [x] Memory-mapped I/O crossbar decoding BRAM and peripheral address spaces.
  - [x] UART telemetry transmitter (115200 baud) and 8-digit 7-segment display driver.
- [x] **Phase 4: Milestone 1 Bring-Up & Top SoC Integration**
  - [x] Top-level FPGA SoC wrapper (`rv32im_iron_dome_top.v`) wiring CPU, memory, MMIO, physics, and VGA.
  - [x] Digilent Nexys A7-100T master pin constraints (`nexys_a7_vga.xdc`).
  - [x] Active-low CPU reset handling for Nexys A7 button.
  - [x] Automated Vivado project setup scripts (`setup_project.tcl`, `load_project.tcl`, `verify.tcl`).
  - [x] Full closed-loop system simulation (`tb_rv32im_top_system.v`) executing program instructions and validating hardware registers with 0 errors.
- [x] **Phase 5: Tracking Kernel Polish, Benchmarks & FPGA Bitstream**
  - [x] Autonomous radar-to-turret closed-loop tracking kernel (`iron_dome_player.s`).
  - [x] Multiplier & divider speedup benchmarking vs software golden model (29.9x overall speedup).
  - [x] Post-synthesis resource utilization and 100 MHz timing closure sign-off (+0.842 ns WNS).
  - [x] Bitstream generation and physical hardware programming automation (`build_and_program.tcl`).
