# Recreate the standalone CNN RTL project in AMD Vivado.
# Usage (Vivado Tcl Console): source /path/to/repo/create_project.tcl
# Usage (shell, with Vivado on PATH): vivado -mode batch -source create_project.tcl
set ROOT [file dirname [file normalize [info script]]]
set PROJ_DIR [file join $ROOT build vivado]
set PROJ_NAME cnn_accelerator
set PART xc7z020clg484-1

set rtl_rel [list rtl/pe/mac_pe.v rtl/pe/pe_array_4x4.v rtl/memory/line_buffer.v rtl/memory/ping_pong_ctrl.v rtl/activation/activation_unit.v rtl/top/cnn_accelerator_top.v]
set tb_rel [list tb/tb_mac_pe.v tb/tb_activation_unit.v tb/tb_cnn_top.v]
set rtl_files {}
set tb_files {}
foreach f $rtl_rel {
    set p [file join $ROOT $f]
    if {![file isfile $p]} {error "Missing RTL source: $p"}
    lappend rtl_files $p
}
foreach f $tb_rel {
    set p [file join $ROOT $f]
    if {![file isfile $p]} {error "Missing testbench: $p"}
    lappend tb_files $p
}
set xdc [file join $ROOT constraints standalone_clock.xdc]
if {![file isfile $xdc]} {error "Missing constraint file: $xdc"}
set xpr [file join $PROJ_DIR ${PROJ_NAME}.xpr]
if {[file exists $xpr]} {
    error "Project already exists at $xpr. Open it, or remove build/vivado to regenerate."
}
file mkdir $PROJ_DIR
create_project $PROJ_NAME $PROJ_DIR -part $PART
set_property simulator_language Verilog [current_project]
set_property target_simulator XSim [current_project]
add_files -fileset sources_1 -norecurse $rtl_files
add_files -fileset sim_1 -norecurse $tb_files
add_files -fileset constrs_1 -norecurse $xdc
set_property top cnn_accelerator_top [get_filesets sources_1]
set_property top tb_mac_pe [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
set_property -name xsim.compile.incremental -value false -objects [get_filesets sim_1]
set_property -name xsim.simulate.runtime -value all -objects [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Standalone project created: $xpr"
puts "Select tb_mac_pe, tb_activation_unit, or tb_cnn_top as the simulation top."
puts "Synthesis top: cnn_accelerator_top. AXI PS/PL integration is not included."
