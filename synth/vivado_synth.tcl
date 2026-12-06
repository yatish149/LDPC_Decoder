# -----------------------------------------------------------------------------
# Vivado synthesis + place & route of the LDPC decoder core (out-of-context)
#   Target: Digilent Zybo Z7 (Zynq-7000)
#     Zybo Z7-20 -> xc7z020clg400-1 (default)    Zybo Z7-10 -> xc7z010clg400-1
#   Run from the Vivado Tcl Shell:
#     cd <path>/ldpc_min/synth
#     source vivado_synth.tcl
#   or from a command prompt:  vivado -mode batch -source vivado_synth.tcl
#   Outputs in synth/vivado_out/: util.rpt, timing.rpt, critical_path.rpt
# -----------------------------------------------------------------------------
set part   xc7z020clg400-1
set period 20.0                     ;# 50 MHz target clock, ns

set here [file dirname [file normalize [info script]]]
set rtl  [file normalize "$here/../rtl"]
file mkdir "$here/vivado_out"
cd "$here/vivado_out"

read_verilog -sv [list "$rtl/ldpc_pkg.sv" "$rtl/ldpc_decoder.sv"]

set fp [open clk.xdc w]
puts $fp "create_clock -period $period -name clk \[get_ports clk\]"
close $fp
read_xdc -mode out_of_context clk.xdc

synth_design -top ldpc_decoder -part $part -mode out_of_context
report_utilization -file util_synth.rpt

opt_design
place_design
route_design

report_utilization    -file util.rpt
report_timing_summary -file timing.rpt
report_timing -max_paths 1 -path_type full -file critical_path.rpt

set wns  [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
set fmax [expr {1000.0 / ($period - $wns)}]
puts "=================================================================="
puts " Part: $part   target period: $period ns"
puts " WNS = $wns ns   ->   Fmax ~ [format %.1f $fmax] MHz"
puts " Reports: [pwd]/util.rpt, timing.rpt, critical_path.rpt"
puts "=================================================================="
