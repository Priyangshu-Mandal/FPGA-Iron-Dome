# RV32IM Iron Dome on FPGA

Group 4 course project targeting the **Digilent Nexys A7-100T** (`xc7a100tcsg324-1`).

We built an autonomous Iron Dome missile defense simulator on an Artix-7 FPGA powered by our own 5-stage RV32IM RISC-V processor written from scratch in Verilog. There is no MicroBlaze, no vendor CPU IP, and no external RAM. The CPU core, M-extension math units, 60 Hz physics engine, particle system, beam-racing 640x480 VGA controller, and UART/display drivers all run on-chip at **100 MHz**.

A bare-metal RISC-V program (`sw/iron_dome_player.s`) runs on the CPU to manage target engagements, coordinate turret launches across board switches and Raid Mode waves over memory-mapped I/O, and stream status telemetry over USB-UART (`115,200` baud), LEDs, and the 8-digit 7-segment display.

## What actually runs on hardware vs. software

People ask this a lot, so here is the exact boundary between what the Verilog hardware does on its own and what runs on the RISC-V core.

Everything below runs purely in FPGA hardware (zero CPU instructions involved):
- The 5-stage RV32IM core (`rtl/pipeline_5stage/`) runs at 100 MHz with full forwarding, load-use stalls, and branch flushes. `rv32m_mul.v` executes `MUL*` on Artix-7 DSP48E1 slices in 3 cycles, and `rv32m_div.v` runs `DIV*/REM*` in a 34-cycle Radix-2 restoring divider (1 cycle on divide-by-zero).
- `lfsr32.v` (32-bit Fibonacci LFSR) and `obj_engine.v` spawn waves automatically, including overhead arcs and left/right flank attacks (`SW[15]` switches from 1 threat to 1-5 simultaneous threats).
- `obj_engine.v` steps up to 5 threats and 6 interceptors every 60 Hz `frame_tick` in Q10.6 fixed point (`gravity = 4`, or `0.0625 px/frame^2`), runs the `5 x 6` Axis-Aligned Bounding Box (`|dx| < 12`, `|dy| < 12` px) collision checks, tests the 2-stage elliptical dome shield and turret perimeters for breaches, enforces 1 ms (`100,000`-cycle) cooldowns, and clamps `cmd_vx` to `+/- 384`.
- `vga_timing.v`, `renderer.v`, and `particle_engine.v` drive 640x480 @ 60 Hz VGA timing (`100 MHz / 4` pixel strobe) and compute every pixel color on the fly with zero framebuffer RAM. `particle_engine.v` updates 32 particle slots (16 explosion shrapnel with gravity + 16 trailing smoke puffs fading across a 4-bit heat palette) with zero CPU overhead.
- `dome_mmio.v` auto-triggers `ballistic_lead_solver.v`, `turret_dispatcher.v`, and `cordic_engine.v` whenever a threat spawns, computing quadratic impact time/position, threat classification, closest available battery, distance, elevation angle, and launch velocities in `0x8000_0040 - 0x8000_0058`.
- `uart_tx.v` serializes 8N1 UART frames at 115,200 baud (`868` clocks/bit), while `sevseg_led_controller.v` drives the 8-digit 7-segment display and 16 BCD LEDs directly from hardware counters.

What runs in software (bare-metal RV32IM assembly in `sw/iron_dome_player.s`):
- Polls `0x8000_0004` (`STATUS`) for threat spawns, active hits/breaches, switch states (`SW[5:0]`), and Multi-Threat Raid Mode (`SW[15]`).
- Coordinates target acquisition, frame-coherent sensor reads (`FRAME_CNT`), retry/cooldown backoff, and multi-target salvo sequencing (`CTRL.launch` / `CTRL.ack`).
- Programs turret selection and launch velocities via MMIO using M-extension integer arithmetic (`mul`/`div`) for kinematics adjustments and safety clamping.
- Formats and streams ASCII telemetry (`== IRON DOME ONLINE ==`, `L<id>`, `H`, `M`, `D`) over UART.

## Accelerator latency & speedup numbers

All cycle counts below come straight from the RTL state machines and `xsim` simulation at `100 MHz` (`10 ns` period):

- `rv32m_mul.v`: fixed 3 clock cycles (`30 ns`) for `MUL`, `MULH`, `MULHSU`, and `MULHU` via DSP48E1 slices, instead of multi-dozen-cycle software shift-and-add loops.
- `rv32m_div.v`: 34 clock cycles (`340 ns`) for `DIV`, `DIVU`, `REM`, and `REMU`, plus a 1-cycle (`10 ns`) fast abort on divide-by-zero (`b == 0`).
- `ballistic_lead_solver.v`: 20 cycles (`0.20 us`) from `start` to `done` (16-step non-restoring integer square root + quadratic impact solver) across widened `[15, 625]` px threat bounds.
- `turret_dispatcher.v`: 2 cycles (`0.02 us`) to latch distances and reduce all 6 turrets through a parallel comparator tree while masking disabled, in-flight, and cooling-down batteries.
- `cordic_engine.v`: 19 cycles (`0.19 us`) to run 16 shift-add CORDIC iterations alongside two 16-cycle restoring bit-serial dividers for distance, elevation angle, and velocity clamping.
- Full `dome_mmio` auto-pipeline (`thr_alive` -> `auto_solution_ready`): measured in `xsim` at 44 clock cycles (`0.44 us`) inside the top-level SoC (45 cycles / `0.45 us` standalone `dome_mmio`) to go from radar spawn to a complete intercept solution in `0x44-0x58`.
- Hardware accelerator pipeline vs. pure CPU software baseline (`xsim` Threat #1 comparison): solving a full iterative intercept search in RV32IM assembly on Threat #1 (`x = 660, y = 78, vx = -191, vy = 180`) took 18,591 clock cycles (`185.91 us`, ~1.1% of a 60 Hz frame budget) even with hardware `mul`/`div`. Offloading quadratic impact solving, battery selection, and vector calculation into the dedicated MMIO accelerator pipeline cuts that to 44 cycles (`0.44 us`), which is ~422x faster.

## Design & Vivado notes

### Why beam-racing VGA instead of a framebuffer
A 640x480 12-bit RGB framebuffer needs about `3.68 Mbits` (~450 KB), which would burn roughly 75% of the XC7A100T's `4.86 Mbits` of Block RAM before even adding CPU memory. Instead, `vga_timing.v` pulses `pix_en` every 4 clocks (`25 MHz`) across an `800 x 525` scan, `renderer.v` determines each pixel's RGB value combinationally from live `(hc, vc)` beam coordinates, and `vga_engine_top.v` registers the final RGB/sync outputs on `pix_en` so nothing glitches on a monitor. Zero video RAM used.

### 4 KB IMEM / DMEM & bus write isolation
`instr_mem` and `data_mem` (`rtl/memory.v`) are `1024 x 32` words (`4 KB`) each. Any data access with `addr[31:28] == 4'h8` routes to `dome_mmio.v` instead of RAM, and `data_mem.we` is gated with `!is_mmio_write` in `rv32im_iron_dome_top.v` so peripheral writes never corrupt `DMEM`.  
Also, `MEM_FILE` defaults to bare `"imem.hex"` / `"dmem.hex"` (not `"mem/imem.hex"`). Vivado runs synthesis inside `.runs/synth_1/`, where a relative `mem/` path fails and silently turns IMEM into all `NOP`s; bare filenames resolve cleanly against Vivado Memory Files, while simulation checks the working directory first and falls back to `mem/`.

### Active-low reset & timing constraints
- On the Nexys A7, `CPU_RESETN` (Pin `C12`) is active-low (`0` when pressed). `pipeline_5stage` uses active-low reset while all peripherals use active-high reset, so `rv32im_iron_dome_top.v` feeds raw `rst` to the CPU and `sys_rst = ~rst` to everything else.
- In `constraints/nexys_a7_vga.xdc`, `vga_*_reg*` gets a 4-cycle `set_multicycle_path` because it only updates on the 25 MHz `pix_en` strobe. `sevseg_led_controller.v` uses combinational 32-bit `/` and `%` (~118+ logic levels deep) to calculate accuracy % and BCD digits; since that logic only feeds human-speed LEDs and 7-segment digits, we applied `set_false_path` to `*u_display*led_reg*` and the `led`, `seg`, `an`, `dp` ports so the 100 MHz CPU and physics paths close timing cleanly.

## Nexys A7-100T Controls & Readouts

| I/O | Pin / Signal | Behavior |
| :--- | :--- | :--- |
| Reset | `CPU_RESETN` (`C12`) | Active-low hardware reset; restarts CPU, stats, LFSR, and UART banner |
| Turret switches | `SW[5:0]` | Enable/disable Turrets 0..5 individually (`X = 45, 120, 160, 480, 520, 595` px) |
| Raid Mode | `SW[15]` (`V10`) | `0` = single threat per wave, `1` = 1 to 5 simultaneous threats + salvo fire |
| VGA port | `vga_r/g/b[3:0]`, `hs`, `vs` | 640x480 @ 60 Hz display |
| 7-Seg `AN[7:4]` | Upper 4 digits | Interception accuracy % (`kills / (kills + misses) * 100`) with DP on Digit 4 |
| 7-Seg `AN[3:0]` | Lower 4 digits | Confirmed interception kills (`score`) in BCD |
| `LED[7:0]` | Lower 8 LEDs | Dome/turret breaches (`miss_count`) in BCD (`[3:0]` ones, `[7:4]` tens) |
| `LED[15:8]` | Upper 8 LEDs | Harmless decoys ignored (`ignored_count`) in BCD (`[11:8]` ones, `[15:12]` tens) |
| USB-UART | `uart_tx` (`D4`) | 115,200 8N1 ASCII stream (`== IRON DOME ONLINE ==`, `L<id>`, `H`, `M`, `D`) |

## Memory & MMIO Register Map

Transactions with `addr[31:28] == 4'h8` hit `dome_mmio.v`; everything else accesses IMEM/DMEM.

| Address | Name | R/W | Description |
| :--- | :--- | :---: | :--- |
| `0x0000_0000 - 0x0000_0FFF` | `IMEM` | R | 4 KB Instruction ROM (`1024 x 32`, `mem/imem.hex`) |
| `0x0000_0000 - 0x0000_0FFF` | `DMEM` | R/W | 4 KB Data BRAM (`1024 x 32`, `mem/dmem.hex`, MMIO writes blocked) |
| `0x8000_0000` | `CTRL` | W | `[0]` launch pulse, `[1]` ack pulse, `[4:2]` `turret_sel` (`0..5`) |
| `0x8000_0004` | `STATUS` | R | `[0]` `thr_alive`, `[1]` `int_any`, `[2]` `hit`, `[3]` `miss`, `[4]` `cd_any`, `[10:5]` `int_alive`, `[16:11]` `cooldown`, `[22:17]` `sw[5:0]`, `[31]` `sw[15]` |
| `0x8000_0008` | `THR_X` | R | Target X (Q10.6, sign-extended) |
| `0x8000_000C` | `THR_Y` | R | Target Y (Q10.6, sign-extended) |
| `0x8000_0010` | `THR_VX` | R | Target Vx (Q10.6, sign-extended) |
| `0x8000_0014` | `THR_VY` | R | Target Vy (Q10.6, sign-extended) |
| `0x8000_0018` | `CMD_VX` | R/W | Launch Vx (Q10.6, clamped to `+/- 384` in hardware) |
| `0x8000_001C` | `CMD_VY` | R/W | Launch Vy (Q10.6) |
| `0x8000_0020` | `FRAME_CNT` | R | 60 Hz frame counter |
| `0x8000_0024` | `LFSR_SEED` | R/W | LFSR seed (writes trigger `seed_load`) |
| `0x8000_0028` | `SCORE` | R | Confirmed interceptions |
| `0x8000_002C` | `UART` | R/W | W: send `wdata[7:0]` at 115,200 baud; R: `bit[0]` = `uart_busy` |
| `0x8000_0030` | `TOTAL_CNT` | R | Total threats spawned |
| `0x8000_0034` | `IGNORED_CNT` | R | Harmless decoys ignored |
| `0x8000_0038` | `SWITCHES` | R | Live `sw[15:0]` state |
| `0x8000_0040` | `ACCEL_CTRL` | R/W | W: `[2:0]` manual BIP/Disp/CORDIC starts, `[3]` `auto_pipeline_en` (default 1); R: flags (`[7]` = `auto_solution_ready`) |
| `0x8000_0044` | `BIP_X_IMPACT` | R/W | R: predicted ground `x_impact` (Q10.6); W: override target X |
| `0x8000_0048` | `BIP_TAU` | R/W | R: predicted flight frames `tau`; W: override `tau` |
| `0x8000_004C` | `DISP_RESULT` | R | `[2:0]` best turret, `[3]` available, `[20:4]` distance |
| `0x8000_0050` | `SOLVED_VX` | R | CORDIC launch Vx (Q10.6, clamped `+/- 384`) |
| `0x8000_0054` | `SOLVED_VY` | R | CORDIC launch Vy (Q10.6) |
| `0x8000_0058` | `CORDIC_TELEM` | R | `[31:16]` Euclidean distance (px), `[15:0]` angle (`65536 = 360 deg`) |

## Files

- `rtl/` - Verilog SoC sources (`rv32im_iron_dome_top.v`, `memory.v`, `rv32m_mul.v`, `rv32m_div.v`, `dome_mmio.v`, `ballistic_lead_solver.v`, `turret_dispatcher.v`, `cordic_engine.v`, `vga_engine_top.v`, `vga_timing.v`, `obj_engine.v`, `particle_engine.v`, `renderer.v`, `lfsr32.v`, `uart_tx.v`, `sevseg_led_controller.v`, `turret_config.vh`) and `rtl/pipeline_5stage/` (`01_fetch_stage.v`..`11_pipeline_5stage.v`, `opcode.vh`).
- `sw/` - `iron_dome_player.s` tracking firmware and compiled `.bin`.
- `mem/` - `imem.hex` (mirrored at `./imem.hex` for `xsim`), `dmem.hex`, and `test_rv32im.hex`.
- `tb/` - 14 unit and system testbenches (`tb_rv32im_top_system.v`, `tb_pipeline_5stage.v`, `tb_hazard_unit.v`, `tb_rv32m_mul.v`, `tb_rv32m_div.v`, `tb_vga_timing.v`, `tb_obj_engine.v`, `tb_renderer.v`, `tb_particle_engine.v`, `tb_uart_tx.v`, `tb_ballistic_lead_solver.v`, `tb_turret_dispatcher.v`, `tb_cordic_engine.v`, `tb_dome_mmio_accel.v`).
- `constraints/` - `nexys_a7_vga.xdc`.
- `sim/` - `missile_generator.py` (Python Q10.6 reference model) and `vid.html` (standalone HTML5 Canvas preview).
- `tools/` - `rvasm.py` (assembles `.s` -> 1024-word `.hex` via RISC-V binutils) and `term_vga.py` (ANSI serial monitor).
- `docs/` - `VGA_SUBSYSTEM.md` and project report documents.
- `IronDome_Project/` + `.tcl` scripts - Vivado project and automation (`setup_project.tcl`, `include_all.tcl`, `load_project.tcl`, `verify.tcl`, `build_and_program.tcl`).

## Building & Running

Requires **AMD/Xilinx Vivado** (2025.2 / 2026.1, target part `xc7a100tcsg324-1`). Python 3.8+ is optional for the sim/UART scripts (`pyserial` for `term_vga.py`), and RISC-V GNU binutils (`riscv64-unknown-elf-*` / `riscv32-unknown-elf-*`) is only needed if you rebuild `sw/iron_dome_player.s`.

**Batch verification + synthesis (Vivado):**
```bash
vivado -mode batch -source verify.tcl
```
This rebuilds the project cleanly via `setup_project.tcl`, runs `tb_rv32im_top_system`, runs `synth_1`, and writes utilization/timing reports under `IronDome_Project/`.

**Quick CLI simulation (`xsim`):**
```bash
xvlog -i rtl -i rtl/pipeline_5stage rtl/pipeline_5stage/*.v rtl/*.v tb/tb_rv32im_top_system.v
xelab -top tb_rv32im_top_system -s sim_top
xsim sim_top -R
```
Unit testbenches in `tb/` run the same way (for example `tb_rv32m_div.v` runs ~1,250 tests with `-R` / `run -all`).

**Generate bitstream & program the Nexys A7 over JTAG:**
```bash
vivado -mode batch -source build_and_program.tcl
```
Or open it in the Vivado GUI:
```bash
vivado -mode batch -source setup_project.tcl
vivado load_project.tcl
```

**Re-assemble firmware (if editing `sw/iron_dome_player.s`):**
```bash
python3 tools/rvasm.py sw/iron_dome_player.s mem/imem.hex
cp mem/imem.hex imem.hex
```

**Python tools:**
```bash
python3 sim/missile_generator.py          # standalone kinematic check
pip install pyserial
python3 tools/term_vga.py /dev/ttyUSB1    # live ANSI radar from FPGA UART
```
You can also open `sim/vid.html` directly in a browser for a standalone trajectory preview.

## Team

| Member | GitHub | Subsystems & Modules |
| :--- | :--- | :--- |
| **Priyangshu Mandal** | [`@Priyangshu-Mandal`](https://github.com/Priyangshu-Mandal) | Hardware divider (`rv32m_div.v`), BRAM wrappers (`memory.v`), UART TX (`uart_tx.v`), 7-seg & LED controller (`sevseg_led_controller.v`), ballistic lead solver (`ballistic_lead_solver.v`), MMIO accelerator integration (`dome_mmio.v`), top-level SoC wiring & verification (`rv32im_iron_dome_top.v`, `tb_rv32im_top_system.v`) |
| **Savan Kalaria** | [`@Sqv1nx`](https://github.com/Sqv1nx) | 32-bit LFSR (`lfsr32.v`), MMIO bus (`dome_mmio.v`), turret dispatcher (`turret_dispatcher.v`), particle engine (`particle_engine.v`), Raid Mode, Python/HTML models (`sim/`), `rvasm.py` / `term_vga.py`, fire-control firmware (`sw/iron_dome_player.s`) |
| **Ritu Raj** | [`@Ritu-Raj-dev`](https://github.com/Ritu-Raj-dev) | VGA timing (`vga_timing.v`), beam-racing renderer (`renderer.v`), fixed-point physics & AABB hit detection (`obj_engine.v`), `vga_engine_top.v`, Nexys A7 constraints (`nexys_a7_vga.xdc`) |
| **Krishiv Mishra** | [`@dimeflame`](https://github.com/dimeflame) | 5-stage RV32IM pipeline (`rtl/pipeline_5stage/`), forwarding & hazard unit (`10_hazard_unit.v`), `tb_hazard_unit.v` |
| **Lakshya Maurya** | [`@LMaurya0`](https://github.com/LMaurya0) | Hardware multiplier (`rv32m_mul.v`), CORDIC engine (`cordic_engine.v`), `tb_rv32m_mul.v`, `tb_cordic_engine.v`, `tb_pipeline_5stage.v`, speed benchmarks |
