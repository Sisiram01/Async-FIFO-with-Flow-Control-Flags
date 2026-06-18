set origin_dir [pwd]
set proj_name "cdc_fifo_sim"
set proj_dir  "${origin_dir}/build/${proj_name}"
set fpga_part "xc7a35tcpg236-1"

create_project $proj_name $proj_dir -part $fpga_part -force
cd $origin_dir

add_files -norecurse [glob ./rtl/*.sv]
update_compile_order -fileset sources_1

add_files -fileset sim_1 -norecurse ./sim/cdc_fifo_tb.sv
set_property top cdc_fifo_tb [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1

set_property -name {xsim.simulate.runtime} -value {50us} -objects [get_filesets sim_1]
launch_simulation -simset sim_1 -mode behavioral

puts "Simulation launched. Check the log for PASS/FAIL results."
