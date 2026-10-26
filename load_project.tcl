# ==============================================================================
# Vivado Loader Script for Iron Dome RV32IM System
# Target Part: xc7a100tcsg324-1 (Digilent Nexys A7-100T)
#
# Usage:
#   From Terminal (GUI):    vivado -mode gui -source load_project.tcl
#   From Terminal (Batch):  vivado -mode batch -source load_project.tcl
#   Inside Vivado Console:  source load_project.tcl
# ==============================================================================

set script_dir [file normalize [file dirname [info script]]]
cd $script_dir

set proj_name "IronDome_Project"
set proj_dir  "$script_dir/$proj_name"
set proj_file "$proj_dir/$proj_name.xpr"
set part_num  "xc7a100tcsg324-1"

puts "================================================================================"
puts "  Loading Iron Dome RV32IM Project into Vivado"
puts "  Target: $part_num (Nexys A7-100T)"
puts "================================================================================"

# 1. Open existing project or create new one
if {[file exists $proj_file]} {
    puts "==> Opening existing project: $proj_file"
    open_project $proj_file
} else {
    puts "==> Creating new project '$proj_name'..."
    create_project -force $proj_name $proj_dir -part $part_num
}

# 2. Add Design Sources (RTL + Memory Files)
puts "==> Adding RTL design sources and memory files..."
set src_files [list \
    ./rtl/rv32im_iron_dome_top.v \
    ./rtl/pipeline_5stage/pipeline_m.v \
    ./rtl/pipeline_5stage/01_fetch_stage.v \
    ./rtl/pipeline_5stage/02_if_id_reg.v \
    ./rtl/pipeline_5stage/03_decode_stage.v \
    ./rtl/pipeline_5stage/04_id_ex_reg.v \
    ./rtl/pipeline_5stage/05_execute_stage.v \
    ./rtl/pipeline_5stage/06_ex_mem_reg.v \
    ./rtl/pipeline_5stage/07_memory_stage.v \
    ./rtl/pipeline_5stage/08_mem_wb_reg.v \
    ./rtl/pipeline_5stage/09_wb_stage.v \
    ./rtl/pipeline_5stage/10_hazard_unit.v \
    ./rtl/pipeline_5stage/11_pipeline_5stage.v \
    ./rtl/pipeline_5stage/opcode.vh \
    ./rtl/turret_config.vh \
    ./rtl/dome_mmio.v \
    ./rtl/lfsr32.v \
    ./rtl/obj_engine.v \
    ./rtl/renderer.v \
    ./rtl/vga_timing.v \
    ./rtl/vga_engine_top.v \
    ./rtl/rv32m_mul.v \
    ./rtl/rv32m_div.v \
    ./rtl/memory.v \
    ./rtl/uart_tx.v \
    ./rtl/sevseg_led_controller.v \
]

foreach f [list ./mem/imem.hex ./mem/dmem.hex ./mem/test_rv32im.hex] {
    if {[file exists $f]} {
        lappend src_files $f
    }
}

add_files -fileset sources_1 -norecurse $src_files

# Set Hex files property to Memory File so Vivado tracks them for synthesis and simulation
catch { set_property file_type "Memory File" [get_files *imem.hex] }
catch { set_property file_type "Memory File" [get_files *dmem.hex] }
catch { set_property file_type "Memory File" [get_files *test_rv32im.hex] }

# 3. Add Constraints
puts "==> Adding timing and physical constraints..."
if {[file exists ./constraints/nexys_a7_vga.xdc]} {
    add_files -fileset constrs_1 -norecurse ./constraints/nexys_a7_vga.xdc
}

# 4. Add Simulation Sources
puts "==> Adding simulation sources..."
set sim_files [list \
    ./tb/tb_rv32im_top_system.v \
    ./tb/tb_rv32m_mul.v \
    ./tb/tb_rv32m_div.v \
    ./tb/tb_uart_tx.v \
]

set valid_sim_files [list]
foreach sf $sim_files {
    if {[file exists $sf]} {
        lappend valid_sim_files $sf
    }
}
if {[llength $valid_sim_files] > 0} {
    add_files -fileset sim_1 -norecurse $valid_sim_files
}

# 5. Set Top Modules
puts "==> Setting top modules..."
set_property top rv32im_iron_dome_top [current_fileset]
set_property top tb_rv32im_top_system [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]

# 6. Update Compile Order
puts "==> Updating compile order..."
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "================================================================================"
puts "  Project successfully loaded!"
puts "  Top Module:       rv32im_iron_dome_top"
puts "  Simulation Top:   tb_rv32im_top_system"
puts "  Constraints:      constraints/nexys_a7_vga.xdc"
puts "  Firmware ROM:     mem/imem.hex (from sw/iron_dome_player.s)"
puts ""
puts "  Quick Commands:"
puts "    Run Simulation: launch_simulation"
puts "    Run Synthesis:  launch_runs synth_1 -jobs 8; wait_on_run synth_1"
puts "    Generate Bits:  launch_runs impl_1 -to_step write_bitstream -jobs 8; wait_on_run impl_1"
puts "================================================================================"
