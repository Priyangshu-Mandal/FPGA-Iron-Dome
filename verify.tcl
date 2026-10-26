# ==============================================================================
# Automated Verification Script for Iron Dome RV32IM System
# Run via: vivado -mode batch -source verify.tcl
# ==============================================================================

set script_dir [file normalize [file dirname [info script]]]
cd $script_dir

# 1. Rebuild clean project from repository sources
puts "==> Sourcing setup_project.tcl..."
source "./setup_project.tcl"

# 2. Behavioral Simulation
puts "==> Running behavioral simulation with tb_rv32im_top_system..."
set_property top tb_rv32im_top_system [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1

set xsim_dir "./IronDome_Project/IronDome_Project.sim/sim_1/behav/xsim"
file mkdir "$xsim_dir/mem"
foreach hex_file [list imem.hex dmem.hex test_rv32im.hex] {
    if {[file exists "./mem/$hex_file"]} {
        file copy -force "./mem/$hex_file" "$xsim_dir/mem/"
        file copy -force "./mem/$hex_file" "$xsim_dir/"
    }
}

launch_simulation -simset sim_1 -mode behavioral
run 2000ns

# 3. Synthesis Verification
puts "==> Launching synthesis check..."
reset_run synth_1
launch_runs synth_1 -jobs 4
wait_on_run synth_1

set synth_status [get_property STATUS [get_runs synth_1]]
puts "==> Synthesis Status: $synth_status"

if {[get_property PROGRESS [get_runs synth_1]] ne "100%"} {
    puts "==> Verification FAILED: Synthesis did not reach 100%."
    exit 1
}

open_run synth_1
report_utilization -file "./IronDome_Project/synth_utilization.rpt"
report_timing_summary -file "./IronDome_Project/synth_timing.rpt"

puts "==> ALL VERIFICATION CHECKS COMPLETED."
