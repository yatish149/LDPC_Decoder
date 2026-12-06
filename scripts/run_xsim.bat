@echo off
rem ---------------------------------------------------------------------------
rem Run the UVM testbench in Vivado xsim on Windows (open a Vivado command prompt)
rem   usage: scripts\run_xsim.bat [ldpc_noiseless_test | ldpc_noisy_test]
rem ---------------------------------------------------------------------------
set TEST=%1
if "%TEST%"=="" set TEST=ldpc_noisy_test
set ROOT=%~dp0..
if not exist "%ROOT%\sim" mkdir "%ROOT%\sim"
cd /d "%ROOT%\sim"

call xvlog -sv -L uvm -i "%ROOT%\tb\uvm" "%ROOT%\rtl\ldpc_pkg.sv" "%ROOT%\rtl\ldpc_decoder.sv" "%ROOT%\tb\ldpc_ref_pkg.sv" "%ROOT%\tb\uvm\ldpc_if.sv" "%ROOT%\tb\uvm\ldpc_tb_pkg.sv" "%ROOT%\tb\uvm\tb_top.sv" || exit /b 1
call xelab -L uvm -timescale 1ns/1ps -debug typical -s tb_snap tb_top || exit /b 1
call xsim tb_snap -R -testplusarg UVM_TESTNAME=%TEST%
