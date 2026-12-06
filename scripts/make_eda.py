#!/usr/bin/env python3
"""Merge the project into eda_playground/design.sv and eda_playground/testbench.sv"""
import os, re
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
def body(p):
    return open(os.path.join(R, p)).read().replace("`timescale 1ns/1ps\n", "").rstrip() + "\n"
hdr = lambda t: "// " + "=" * 77 + "\n// " + t + "\n// " + "=" * 77 + "\n"
design = "`timescale 1ns/1ps\n// EDA Playground design.sv -- minimal 5G NR LDPC decoder\n\n"
for f in ["rtl/ldpc_pkg.sv", "rtl/ldpc_decoder.sv"]:
    design += hdr(f) + body(f) + "\n"
pkg = re.sub(r'^\s*`include "(ldpc_\w+\.svh)"\s*$',
             lambda m: hdr("tb/uvm/" + m.group(1)) + body("tb/uvm/" + m.group(1)),
             body("tb/uvm/ldpc_tb_pkg.sv"), flags=re.M)
tb = ("`timescale 1ns/1ps\n// EDA Playground testbench.sv -- UVM testbench (select UVM 1.2)\n"
      "// Run Options: +UVM_TESTNAME=ldpc_<name>_test  (noiseless noisy pattern random early_term max_iter nms rate_sweep)\n\n")
for f in ["tb/ldpc_ref_pkg.sv", "tb/uvm/ldpc_if.sv"]:
    tb += hdr(f) + body(f) + "\n"
tb += hdr("tb/uvm/ldpc_tb_pkg.sv") + pkg + "\n" + hdr("tb/uvm/tb_top.sv") + body("tb/uvm/tb_top.sv")
os.makedirs(os.path.join(R, "eda_playground"), exist_ok=True)
open(os.path.join(R, "eda_playground/design.sv"), "w").write(design)
open(os.path.join(R, "eda_playground/testbench.sv"), "w").write(tb)
print("wrote eda_playground/design.sv and eda_playground/testbench.sv")
