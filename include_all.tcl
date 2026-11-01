# ==============================================================================
# Comprehensive Vivado Source Loader for Iron Dome RV32IM System
# Target Part: xc7a100tcsg324-1 (Digilent Nexys A7-100T)
#
# Usage:
#   Inside Vivado GUI Tcl Console:
#     source [pwd]/include_all.tcl
#
#   From Terminal:
#     cd [pwd] && vivado -mode batch -source include_all.tcl
# ==============================================================================

set script_dir [file normalize [file dirname [info script]]]
if {$script_dir eq "" || $script_dir eq "."} {
    set script_dir "[pwd]"
}
cd $script_dir

set proj_name "IronDome_Project"
set proj_dir  "$script_dir/$proj_name"
set proj_file "$proj_dir/$proj_name.xpr"
set part_num  "xc7a100tcsg324-1"

puts "================================================================================"
puts "  Including ALL Project Sources into Vivado ($part_num)"
puts "================================================================================"

# 1. Open or Create Project (guarded for running GUI sessions)
if {[current_project -quiet] eq ""} {
    if {[file exists $proj_file]} {
        puts "==> Opening project: $proj_file"
        open_project $proj_file
    } else {
        puts "==> Creating project: $proj_name"
        create_project -force $proj_name $proj_dir -part $part_num
    }
}

# 2. Remove obsolete / conflicting single-module pipeline if present
if {[get_files -quiet *pipeline_m.v] ne ""} {
    puts "==> Removing obsolete pipeline_m.v..."
    remove_files [get_files *pipeline_m.v]
}

# 3. Collect ALL Design Sources
puts "==> Scanning and adding ALL design sources..."
set rtl_files  [glob -nocomplain [file join $script_dir "rtl" "*.v"]]
set pipe_files [glob -nocomplain [file join $script_dir "rtl" "pipeline_5stage" "*.v"]]
set vh_files   [concat [glob -nocomplain [file join $script_dir "rtl" "*.vh"]] \
                       [glob -nocomplain [file join $script_dir "rtl" "pipeline_5stage" "*.vh"]]]
set mem_files  [glob -nocomplain [file join $script_dir "mem" "*.hex"]]

# Filter out pipeline_m.v
set filtered_rtl [list]
foreach f [concat $rtl_files $pipe_files] {
    if {[file tail $f] ne "pipeline_m.v"} {
        lappend filtered_rtl $f
    }
}

set all_sources [concat $filtered_rtl $vh_files $mem_files]
add_files -fileset sources_1 -norecurse $all_sources

# 4. Set File Properties for Headers and Memory Files
foreach f [get_files -quiet *.vh] {
    set_property file_type "Verilog Header" $f
}
foreach f [get_files -quiet *.hex] {
    set_property file_type "Memory File" $f
}

# 5. Set Include Directories
set inc_dirs [list [file join $script_dir "rtl"] [file join $script_dir "rtl" "pipeline_5stage"]]
set_property include_dirs $inc_dirs [current_fileset]
set_property include_dirs $inc_dirs [get_filesets sim_1]

# 6. Collect and Add Constraints
puts "==> Scanning and adding constraints..."
set xdc_files [glob -nocomplain [file join $script_dir "constraints" "*.xdc"]]
if {[llength $xdc_files] > 0} {
    add_files -fileset constrs_1 -norecurse $xdc_files
}

# 7. Collect and Add Simulation Sources
puts "==> Scanning and adding ALL simulation sources..."
set sim_files [glob -nocomplain [file join $script_dir "tb" "*.v"]]
if {[llength $sim_files] > 0} {
    add_files -fileset sim_1 -norecurse $sim_files
}

# 8. Set Top-Level Modules
puts "==> Setting top modules..."
set_property top rv32im_iron_dome_top [current_fileset]
if {[get_filesets -quiet sim_1] ne ""} {
    set_property top tb_rv32im_top_system [get_filesets sim_1]
    set_property top_lib xil_defaultlib [get_filesets sim_1]
}

# 9. Update Hierarchy and Compile Orders
puts "==> Updating compile order..."
update_compile_order -fileset sources_1
if {[get_filesets -quiet sim_1] ne ""} {
    update_compile_order -fileset sim_1
}

# 10. Summary
puts "================================================================================"
puts "  ALL sources successfully included!"
puts "    Design Sources  : [llength $filtered_rtl] Verilog modules, [llength $vh_files] headers, [llength $mem_files] memory hexes"
puts "    Constraints     : [llength $xdc_files] XDC files"
puts "    Sim Sources     : [llength $sim_files] testbenches"
puts "    Top Module      : [get_property top [current_fileset]]"
puts "================================================================================"
