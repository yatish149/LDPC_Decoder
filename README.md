# 5G NR LDPC Decoder — SystemVerilog RTL + UVM

## Spec
| Item | Value |
|---|---|
| Standard | 3GPP TS 38.212 LDPC, base graph 2 (all 42 rows), official shift table (i_LS = 0) |
| Lifting size | Z = 2 |
| Code rate | `num_layers` = 4..42 base rows → 8 + 2L bits on air: rate 12/16 (L=4) down to 12/92 (L=42) |
| Info bits | 12 info + 8 filler (known 0); bits 0–3 punctured |
| Algorithm | Layered min-sum, selectable: offset (0.5) or normalised (×0.75) |
| Iterations | 1–15 (`max_iter`), early termination when all active parity checks pass |
| Datapath | 2-stage pipeline per layer: RD (read APP + rebuild R) → WR (min-sum update, write back) |
| R storage | compressed per row and lane: min1, min2, index, sign, Q signs (29 bits instead of 80) |
| Input | streamed, one base column (2 LLRs) per beat over valid/ready |
| Latency | (2L + 1) × iterations clocks from the edge accepting the last beat to the edge raising done ((2L + 1) × iterations + 1 counting the beat cycle) |

### Ports (`rtl/ldpc_decoder.sv`)
| Port | Dir | Description |
|---|---|---|
| `clk`, `rst_n` | in | clock, async active-low reset |
| `llr_valid`, `llr_ready`, `llr_data[15:0]` | in/out/in | one column per beat: columns 0 … 9+L, lane j in `[j*8 +: 8]`. Columns 0–1 = 0 (punctured), 6–9 = +127 (fillers) |
| `num_layers[5:0]` | in | rows 4–42 (clamped), sampled with the first beat |
| `max_iter[3:0]` | in | iteration limit 1–15 (0 → 1), sampled with the first beat |
| `alg_sel` | in | 0 = offset, 1 = normalised; sampled with the first beat |
| `busy` | out | high from the first beat until done |
| `done` | out | 1-cycle pulse when results are valid |
| `decoded[11:0]`, `parity_ok`, `iter_count[3:0]` | out | results |

`python3 model/gen_pkg.py` regenerates `rtl/ldpc_pkg.sv` (base-graph tables) from the 3GPP table.

## UVM testbench
| Component | File | Role |
|---|---|---|
| Interface | `tb/uvm/ldpc_if.sv` | DUT signals, monitor clocking block, assertions |
| Sequence item | `ldpc_item.svh` | random info, noise, rate, max_iter, algorithm, input gaps → codeword → LLRs |
| Sequences | `ldpc_sequences.svh` | one per test below |
| Sequencer / Driver | `ldpc_agent.svh`, `ldpc_driver.svh` | streams the frame over valid/ready with random idle cycles, waits for done |
| Monitor | `ldpc_monitor.svh` | rebuilds the frame from the beats, captures results at done |
| Agent | `ldpc_agent.svh` | sequencer + driver + monitor |
| Scoreboard | `ldpc_scoreboard.svh` | reference model, prints every frame, MATCH / MISMATCH, per-rate summary |
| Env | `ldpc_env.svh` | agent + scoreboard |
| Tests | `ldpc_tests.svh` | see below |
| Top | `tb_top.sv` | clock, reset, DUT, `run_test()` |

The driver changes inputs on the falling clock edge and the monitor samples through a clocking block, so there are no simulator-dependent races.

Every frame prints:
```
---------------- Frame 33 ----------------
  INPUT    : info sent = ff3 (111111110011), noise = NOISE_HIGH, bits flipped by noise = 25
             rows = 42 (rate 12/92), max_iter = 8, algorithm = normalised
             LLRs = [0 0 0 0 -7 -5 ...]
  DUT      : decoded   = ff3 (111111110011), parity_ok = 1, iterations = 6
  EXPECTED : decoded   = ff3 (111111110011), parity_ok = 1, iterations = 6
  RESULT   : MATCH   (decoded == sent: yes)
```
MATCH = decoded bits, parity_ok and iterations all equal the reference model. "decoded == sent" shows whether the original bits were recovered; with heavy noise that can be "no" even when the design is correct.

### Assertions (in `ldpc_if.sv`)
input data held while valid waits for ready · no ready while decoding · busy after the first beat · idle and ready at done · done is a 1-cycle pulse · no X at done · iter_count in 1..max_iter · a parity failure uses exactly max_iter · latency = (2L + 1) × iterations + 1 · no hang.

### Tests
| Test | Frames | What |
|---|---|---|
| `ldpc_noiseless_test` (default) | 20 | no noise — must decode correctly in 1 iteration |
| `ldpc_noisy_test` | 30 | low / medium / high noise |
| `ldpc_pattern_test` | 16 | all 0s, all 1s, alternating, walking 1 |
| `ldpc_random_test` | 50 | everything random |
| `ldpc_early_term_test` | 20 | limit 15, little noise — decoder stops early |
| `ldpc_max_iter_test` | 32 | high noise, every limit 0..15 twice |
| `ldpc_nms_test` | 30 | normalised min-sum, noisy |
| `ldpc_rate_sweep_test` | 35 | high noise at rows 4, 6, 8, 12, 20, 30, 42 |

All tests use random code rates (unless fixed by the test) and random idle cycles on the input stream. `+NFRAMES=<n>` changes the frame count.

## Run on EDA Playground
1. Paste `eda_playground/design.sv` into design.sv and `eda_playground/testbench.sv` into testbench.sv.
2. Sidebar: UVM / OVM = UVM 1.2, simulator = Synopsys VCS.
3. Compile Options: `-timescale=1ns/1ns +vcs+flush+all +warn=all -sverilog -ntb_opts uvm-1.2`
4. Run Options: `+UVM_TESTNAME=ldpc_rate_sweep_test +UVM_NO_RELNOTES` (or any test above; empty = noiseless test).
5. Run. End of log: SUMMARY block and `*** TEST PASSED ***`.

`python3 scripts/make_eda.py` regenerates the two EDA files from the source tree.

## Verified before delivery (Verilator 5.048 + Accellera UVM, same two EDA files)
| Check | Result |
|---|---|
| All 8 UVM tests | 233/233 frames MATCH, all PASSED, no assertion failures |
| `ldpc_random_test`, 3 extra seeds × 200 frames | 0 MISMATCH, PASSED |
| Noiseless and pattern frames | all decoded correctly in 1 iteration, at every rate |
| Planted bug: wrong sign rebuilding R from the compressed store | 19 MISMATCH, TEST FAILED |
| Planted bug: llr_ready high while decoding | assertion `a_no_ready_while_decoding` fires |
| Planted bug: parity check ignores extension rows | 5 MISMATCH (early stop at wrong iteration), TEST FAILED |
| Smoke: RTL and SV model vs independent Python model | 300/300 golden vectors (rates 4–42 rows, random limits, both algorithms) |
| Smoke: 400 random frames RTL vs SV model, random input gaps | all match |
| RTL lint (Verilator `-Wall`) | clean (unused-parameter notes only) |

## Revision results (December 2026)
Everything below is reproducible from this repository; raw data are in `regress/`.

| Item | Command | Output |
|---|---|---|
| UVM regression, 8 tests × 5 seeds | `./scripts/run_uvm_regression.sh` | `regress/uvm_logs/`, `regress/uvm_summary.json` |
| RTL code coverage (Verilator `--coverage-line --coverage-toggle --coverage-expr` build, same 40 runs) | `python3 scripts/code_cov.py regress/cov/*.dat` | `regress/code_coverage.txt` |
| AWGN performance on the RTL (`tb/regress/tb_awgn.sv`) | `./build_awgn/sim +PTS=regress/pts_sweep_a.txt +OUT=regress/awgn_a.csv +SEED=11` (and `_b`, `+SEED=22`) | `regress/awgn_a.csv`, `awgn_b.csv` |
| AWGN statistics | `python3 scripts/analyze_awgn.py regress/awgn_a.csv regress/awgn_b.csv regress/awgn_stats.json` | `regress/awgn_stats.txt` |
| Exhaustive ML benchmark, d_min per rate | `python3 model/ml_bound.py` | `regress/ml_fer.json`, `regress/dmin.json` |
| Figures | `python3 scripts/plot_results.py`, `scripts/plot_layout.py`, `scripts/plot_wave.py` | `regress/fig/` |
| Waveform | build `tb_awgn` with `--trace`, run with `+VCD` | `regress/wave.vcd` |
| FPGA synthesis + P&R (Lattice ECP5, open-source flow) | `./scripts/run_synth.sh` | `synth/ecp5.log`, `synth/pnr.log` |

Build the AWGN testbench:
```
verilator --binary --timing --assert -O3 -Wno-fatal -Wno-lint -Wno-style --top-module tb_awgn \
  rtl/ldpc_pkg.sv rtl/ldpc_decoder.sv tb/ldpc_ref_pkg.sv tb/uvm/ldpc_if.sv tb/regress/tb_awgn.sv \
  -Mdir build_awgn -o sim
```

Headline numbers: 40/40 UVM runs passed, 1,165/1,165 frames MATCH (787 recovered, 348 detected
failures, 30 undetected errors vs. the bits sent); functional coverage 58/58 bins; RTL code
coverage line 94.1 %, branch 97.8 %, expression 100 %, toggle 99.3 %; AWGN: 309,768 frames ×
2 algorithms, RTL = reference model in all 619,536 decodes; Vivado 2025.1, Zynq-7020 (Zybo Z7-20), out of context:
11,047 LUTs (20.8 %), 3,938 FFs (3.7 %), no BRAM/DSP, 19.7 MHz post-route (50 MHz target not met).
Earlier open-source estimate on ECP5 LFE5U-25F: 12,957 LUT4/carry cells (53 %), 1,495 FFs, 13.44 MHz.

The scoreboard now reports two verdicts per frame: RESULT (RTL vs reference model; the pass
criterion) and OUTCOME (decoded vs bits sent: RECOVERED / DETECTED FAILURE / UNDETECTED ERROR).
A zero syndrome means a valid codeword, not necessarily the one that was sent.

## Where each report table and figure comes from
| Report item | Source in this repository |
|---|---|
| Table 1 (d_min per rate) | `python3 model/dmin.py` → `regress/dmin.json` |
| Tables 2–5 (compliance, requirements, interface, parameters) | `rtl/`, `rtl/ldpc_pkg.sv`, TS 38.212 |
| Table 6 (latency / throughput) | `regress/awgn_stats.json` (avg. iterations) + formula (2L+1)·I, checked on every frame in `regress/awgn_*.csv` (`lat` column) |
| Table 7 (Vivado 2025.1, Zynq-7020, post-route) | `synth/vivado_synth.tcl` (run in the Vivado Tcl Shell) → `synth/vivado_out/util.rpt`, `timing.rpt`, `critical_path.rpt`. Earlier open-source ECP5 estimate: `./scripts/run_synth.sh` → `synth/ecp5.log`, `synth/pnr.log` |
| Table 8 (tests) | `tb/uvm/ldpc_tests.svh`, `tb/uvm/ldpc_sequences.svh` |
| Table 9 (UVM regression) | `./scripts/run_uvm_regression.sh` → `regress/uvm_logs/`, `python3 scripts/summarize_uvm.py regress/uvm_logs` |
| Table 10 (frames per code rate in UVM) | `python3 scripts/rate_coverage.py` → `regress/uvm_rate_coverage.json` |
| Table 11 (code coverage) | `python3 scripts/code_cov.py regress/cov_rtl_merged.dat` (RTL entries of the 40 Verilator coverage runs, merged) |
| Table 12 (AWGN results) | `regress/awgn_a.csv`, `awgn_b.csv` → `python3 scripts/analyze_awgn.py ...` → `regress/awgn_stats.txt` |
| Fig. 1, 4, 5, 6 (block diagrams) | `docs/report_figures/` (drawn by hand) |
| Fig. 2 (base graph) | `python3 scripts/make_diagrams.py` (reads `model/5G_bg2.csv`) |
| Fig. 3 (codeword layout) | `python3 scripts/plot_layout.py` |
| Fig. 7 (waveform) | `regress/wave.vcd` → `python3 scripts/plot_wave.py` |
| Fig. 8–14 (performance) | `python3 scripts/plot_results.py` (uses `awgn_stats.json`, `ml_fer.json` from `model/ml_bound.py`) |
| Section 8.3 (undetected-error distances) | `python3 model/undetected_distance.py` → `regress/undetected_distance.txt` |
| Poster figures | `python3 scripts/plot_poster_figs.py`; `POSTER=1 python3 scripts/plot_layout.py` |
