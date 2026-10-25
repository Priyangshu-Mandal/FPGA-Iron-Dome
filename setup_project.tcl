# ==============================================================================
# Setup Vivado Project for Iron Dome RV32IM System
# Target Part: xc7a100tcsg324-1 (Digilent Nexys A7-100T)
# ==============================================================================

set script_dir [file normalize [file dirname [info script]]]
cd $script_dir
set proj_name  "IronDome_Project"
set part_num   "xc7a100tcsg324-1"

puts "==> Creating project '$proj_name'..."
create_project -force $proj_name "./$proj_name" -part $part_num

# 1. Add RTL Design Sources
puts "==> Adding RTL design sources..."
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

add_files -fileset sources_1 $src_files

# Set Hex files property
foreach hex_file [get_files -quiet *.hex] {
    set_property file_type "Memory File" $hex_file
}

# 2. Add Constraints
puts "==> Adding constraints..."
if {[file exists ./constraints/nexys_a7_vga.xdc]} {
    add_files -fileset constrs_1 -norecurse ./constraints/nexys_a7_vga.xdc
}

# 3. Add Simulation Sources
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

# 4. Set Hierarchy Tops
puts "==> Configuring top modules..."
set_property top rv32im_iron_dome_top [current_fileset]
set_property top tb_rv32im_top_system [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]

# 5. Update Compile Order
puts "==> Updating compile order..."
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

puts "==> Done. Project ready at: $script_dir/$proj_name/$proj_name.xpr"
