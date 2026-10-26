# =============================================================================
# Automated Batch Build & Program Script for RV32IM Iron Dome
# =============================================================================
open_project IronDome_Project/IronDome_Project.xpr

puts ">>> Resetting synth_1 to re-read updated imem.hex into BRAM..."
reset_run synth_1

puts ">>> Launching synthesis, implementation, and bitstream generation (8 jobs)..."
launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

set impl_status [get_property STATUS [get_runs impl_1]]
puts ">>> Implementation run status: $impl_status"
if {$impl_status != "write_bitstream Complete!"} {
    puts "ERROR: Bitstream generation did not complete successfully."
    exit 1
}

puts ">>> Connecting to hardware server and programming FPGA..."
open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target

set dev [current_hw_device]
puts ">>> Target device: [get_property PART $dev]"
set_property PROGRAM.FILE {IronDome_Project/IronDome_Project.runs/impl_1/rv32im_iron_dome_top.bit} $dev
program_hw_devices $dev

puts "================================================================================"
puts ">>> SUCCESS: FPGA PROGRAMMED WITH LATEST FIRMWARE (CRLF + UNENGAGED MISS 'M') <<<"
puts "================================================================================"
exit
