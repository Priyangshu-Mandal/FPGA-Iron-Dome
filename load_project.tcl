# ==============================================================================
# Vivado Setup & Load Script for Iron Dome RV32IM System
# Target Part: xc7a100tcsg324-1 (Digilent Nexys A7-100T)
#
# Usage:
#   Inside Vivado GUI Tcl Console:
#     source /home/sqv/bombhit/load_project.tcl
#   Or from Terminal:
#     cd /home/sqv/bombhit && vivado -mode batch -source load_project.tcl
# ==============================================================================

source [file join [file dirname [info script]] "include_all.tcl"]

puts "Quick Commands:"
puts "  Run Synthesis:  reset_run synth_1; launch_runs synth_1 -jobs 8; wait_on_run synth_1"
puts "  Generate Bits:  launch_runs impl_1 -to_step write_bitstream -jobs 8; wait_on_run impl_1"
puts "  Run Sim:        launch_simulation"
