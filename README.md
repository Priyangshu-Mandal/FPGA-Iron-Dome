# Iron Dome Defense System on FPGA (RV32IM SoC)

**Course Project | Group 4**  
**Target Board:** Digilent Nexys A7-100T (Xilinx Artix-7 `xc7a100tcsg324-1`)  
**Current Status:** Architecture specs finalized, initial bring-up & subsystem modeling

---

## Project Overview

This project is an FPGA-based real-time missile defense system modeled after the Iron Dome. 

Instead of running the simulation on a host PC or using an off-the-shelf microcontroller, we are designing a custom 32-bit RISC-V processor from scratch in Verilog (RV32I base integer instruction set + RV32M hardware math extensions). The processor runs a bare-metal predictive ballistics tracking kernel in software, interfacing with dedicated hardware peripherals over a memory-mapped I/O (MMIO) bus:

1. **Threat Radar Module:** Generates and tracks up to 6 simultaneous incoming parabolic rockets using a pseudo-random LFSR.
2. **Turret Battery Controller:** Calculates intercept trajectories and fires defensive counter-missiles from 6 ground batteries.
3. **Hardware Physics & Collision Engine:** Updates positions, velocities, and gravity every frame, evaluating bounding-box hits in hardware.
4. **Direct Beam-Racing VGA Renderer:** Generates a real-time 640x480 @ 60 Hz visual display directly on a monitor.

---

## Key Design Decisions

### Why Hardware RV32M (Multiplier & Divider)?
Real-time trajectory prediction requires solving parabolic kinematics with gravity ($y = v_y t - \frac{1}{2} g t^2$) and computing quadratic lead angles. In software emulation, a 32-bit multiplication takes ~120 clock cycles and a division takes ~850 cycles. Running this at 60 frames per second would completely starve the CPU. 
Adding dedicated hardware execution units (`rv32m_mul` pipelined into DSP48E1 slices, and `rv32m_div` using a 33-cycle Radix-2 state machine) allows the processor to compute lead angles fast enough to engage multiple incoming threats in real time.

### Why Direct Beam-Racing Graphics?
A standard 640x480 display with 12-bit RGB color needs ~3.7 Mbits of memory for a single framebuffer. The Nexys A7-100T FPGA has 4.86 Mbits of Block RAM in total, meaning a traditional framebuffer would consume almost the entire on-chip memory budget, leaving almost nothing for instruction and data memories. 
To solve this, we are using a **direct beam-racing renderer**. Instead of storing pixels in RAM, the rendering logic calculates pixel colors on the fly based on current raster coordinates $(x, y)$, rendering the sky, ground, dome shield, missile sprites, and explosions with zero framebuffer BRAM usage.

---

## Team & Work Allocation

We have partitioned the system into 5 independent subsystems so that each team member can implement and test their respective modules before top-level integration:

| Team Member | GitHub Handle | Primary Responsibilities |
| :--- | :--- | :--- |
| **Lakshya Maurya** | `LMaurya0` | **Hardware Multiplier (`rv32m_mul`):** 3-stage pipelined 32x32 multiplier targeting Artix-7 DSP48E1 slices (`MUL`, `MULH`, `MULHSU`, `MULHU`), multiplier testbenches, and C benchmark workloads. |
| **Priyangshu Mandal** | `Priyangshu-Mandal` | **Hardware Divider (`rv32m_div`) & Top SoC:** 33-cycle Radix-2 restoring divider, dual-port BRAM memory model, UART telemetry transmitter, 7-segment display driver, and top-level SoC wrapper. |
| **Krishiv Mishra** | `dimeflame` | **5-Stage Pipeline Core:** Individual pipeline stage datapaths (Fetch, Decode, Execute, Memory, WB), hazard detection unit (load-use stalls and branch misprediction flushes), forwarding network, and system testbench. |
| **Ritu Raj** | `Ritu-Raj-dev` | **VGA Graphics & Physics Engine:** 640x480@60Hz timing generator, beam-racing compositor, Q10.6 fixed-point trajectory physics, AABB bounding-box collision detection, and Nexys A7 pin constraints. |
| **Savan Kalaria** | `Sqv1nx` | **Threat Generation & Aim Software:** 32-bit Galois LFSR threat generator, MMIO register decoder, Python reference trajectory model (`missile_generator.py`), and bare-metal tracking player firmware in RISC-V assembly. |

---

## Requirements:
- **FPGA Synthesis & PnR:** AMD/Xilinx Vivado (2022.x or later). Target device: `xc7a100tcsg324-1`.
- **Simulation:** Vivado Simulator (`xsim`) or Icarus Verilog (`iverilog` + `gtkwave`).
- **Software / Sim Scripts:** Python 3.8+ (for running trajectory verification scripts).
- **RISC-V Toolchain (for firmware development):** `riscv32-unknown-elf-gcc` or custom assembler in `tools/`.

---

## Current Roadmap & Milestones

- [ ] **Phase 1: Project Scaffolding & Specifications**
  - [x] Repository structure, opcode header definitions, and base `.gitignore`.
  - [ ] Standalone multiplier, divider, and VGA timing skeletons.
- [ ] **Phase 2: Subsystem Design & Unit Testbenches**
  - [ ] Verify `rv32m_mul` (DSP48 pipelined) and `rv32m_div` (Radix-2 33 cycles) with unit testbenches.
  - [ ] Implement individual 5-stage CPU pipeline modules.
  - [ ] Test VGA timing generator and beam-racing background graphics.
- [ ] **Phase 3: Hazard Interlocking, Peripherals & MMIO**
  - [ ] Pipeline hazard unit (load-use stalls, branch flushes, operand forwarding).
  - [ ] Connect MMIO bus decoder, UART telemetry, and 7-segment display.
  - [ ] Test fixed-point ballistics and AABB hit detection in simulation.
- [ ] **Phase 4: Milestone 1 Bring-Up & Top SoC Integration**
  - [ ] Synthesize top SoC wrapper (`rv32im_iron_dome_top.v`) and apply Nexys A7 pin constraints.
  - [ ] Run full closed-loop system simulation (`tb_rv32im_top_system.v`).
- [ ] **Phase 5: Aim Tracking Kernel, Benchmarking & Demo**
  - [ ] Port assembly predictive tracking algorithm to bare-metal instruction memory.
  - [ ] Benchmark hardware M extension speedup vs software emulation.
  - [ ] Final demonstration on physical Nexys A7 FPGA with VGA monitor.

