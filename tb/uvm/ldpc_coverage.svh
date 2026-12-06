// -----------------------------------------------------------------------------
// ldpc_coverage.svh -- functional coverage, sampled by the scoreboard per frame
//
//   Coverage model (58 bins):
//     layers     : 4 | 5-8 | 9-12 | 13-24 | 25-41 | 42          (code rate)
//     limit      : 0 | 1-4 | 5-10 | 11-15                        (max_iter)
//     algorithm  : offset | normalised
//     noise      : none | low (5 dB) | medium (3 dB) | high (1 dB)
//     iterations : 1 | 2-4 | 5-10 | 11-15                        (used)
//     outcome    : recovered | detected failure | undetected error
//     input gaps : 0 % | 10 % | 30 %
//     cross algorithm x noise (8), cross layers x noise (24)
//
//   The same model is kept twice:
//     - a SystemVerilog covergroup (VCS, Questa, Xcelium)
//     - plain bin counters, so simulators without covergroup support
//       (Verilator) still report the numbers
// -----------------------------------------------------------------------------
class ldpc_coverage;

    typedef enum int {RECOVERED, DETECTED_FAIL, UNDETECTED_ERR} outcome_e;

`ifndef VERILATOR
    covergroup cg with function sample(int layers, int lim, bit alg, int noise,
                                       int iters, int outcome, int gap);
        option.per_instance = 1;
        cp_layers : coverpoint layers { bins l4 = {4}; bins l5_8 = {[5:8]}; bins l9_12 = {[9:12]};
                                        bins l13_24 = {[13:24]}; bins l25_41 = {[25:41]}; bins l42 = {42}; }
        cp_limit  : coverpoint lim    { bins zero = {0}; bins low = {[1:4]}; bins mid = {[5:10]}; bins high = {[11:15]}; }
        cp_alg    : coverpoint alg    { bins offset = {0}; bins normalised = {1}; }
        cp_noise  : coverpoint noise  { bins none = {0}; bins low = {1}; bins med = {2}; bins high = {3}; }
        cp_iters  : coverpoint iters  { bins one = {1}; bins few = {[2:4]}; bins mid = {[5:10]}; bins many = {[11:15]}; }
        cp_out    : coverpoint outcome{ bins recovered = {0}; bins detected_fail = {1}; bins undetected_err = {2}; }
        cp_gap    : coverpoint gap    { bins g0 = {0}; bins g10 = {10}; bins g30 = {30}; }
        x_alg_noise    : cross cp_alg, cp_noise;
        x_layers_noise : cross cp_layers, cp_noise;
    endgroup
`endif

    // ---- portable bin counters -------------------------------------------------
    int h_layers [6], h_limit [4], h_alg [2], h_noise [4], h_iters [4], h_out [3], h_gap [3];
    int h_alg_noise [2][4], h_layers_noise [6][4];

    function new();
`ifndef VERILATOR
        cg = new();
`endif
    endfunction

    static function int layer_bin(int l);
        if (l <= 4)  return 0;
        if (l <= 8)  return 1;
        if (l <= 12) return 2;
        if (l <= 24) return 3;
        if (l <= 41) return 4;
        return 5;
    endfunction
    static function int limit_bin(int m);
        if (m == 0)  return 0;
        if (m <= 4)  return 1;
        if (m <= 10) return 2;
        return 3;
    endfunction
    static function int iter_bin(int i);
        if (i <= 1)  return 0;
        if (i <= 4)  return 1;
        if (i <= 10) return 2;
        return 3;
    endfunction
    static function int gap_bin(int g);
        if (g == 0)  return 0;
        if (g == 10) return 1;
        return 2;
    endfunction

    function void sample(int layers, int lim, bit alg, int noise, int iters, outcome_e outcome, int gap);
`ifndef VERILATOR
        cg.sample(layers, lim, alg, noise, iters, int'(outcome), gap);
`endif
        h_layers[layer_bin(layers)]++;
        h_limit[limit_bin(lim)]++;
        h_alg[alg]++;
        h_noise[noise]++;
        h_iters[iter_bin(iters)]++;
        h_out[int'(outcome)]++;
        h_gap[gap_bin(gap)]++;
        h_alg_noise[alg][noise]++;
        h_layers_noise[layer_bin(layers)][noise]++;
    endfunction

    // one line per bin: "COVBIN <name> <hits>" (merged across runs by scripts/merge_cov.py)
    function string report(output real pct);
        string names_l [6] = '{"4", "5-8", "9-12", "13-24", "25-41", "42"};
        string names_m [4] = '{"0", "1-4", "5-10", "11-15"};
        string names_a [2] = '{"offset", "normalised"};
        string names_n [4] = '{"none", "low", "med", "high"};
        string names_i [4] = '{"1", "2-4", "5-10", "11-15"};
        string names_o [3] = '{"recovered", "detected_fail", "undetected_err"};
        string names_g [3] = '{"0", "10", "30"};
        string s = "";
        int hit = 0, tot = 0;
        foreach (h_layers[i]) begin s = {s, $sformatf("\nCOVBIN layers=%s %0d", names_l[i], h_layers[i])}; tot++; hit += (h_layers[i] > 0); end
        foreach (h_limit[i])  begin s = {s, $sformatf("\nCOVBIN limit=%s %0d",  names_m[i], h_limit[i])};  tot++; hit += (h_limit[i]  > 0); end
        foreach (h_alg[i])    begin s = {s, $sformatf("\nCOVBIN alg=%s %0d",    names_a[i], h_alg[i])};    tot++; hit += (h_alg[i]    > 0); end
        foreach (h_noise[i])  begin s = {s, $sformatf("\nCOVBIN noise=%s %0d",  names_n[i], h_noise[i])};  tot++; hit += (h_noise[i]  > 0); end
        foreach (h_iters[i])  begin s = {s, $sformatf("\nCOVBIN iters=%s %0d",  names_i[i], h_iters[i])};  tot++; hit += (h_iters[i]  > 0); end
        foreach (h_out[i])    begin s = {s, $sformatf("\nCOVBIN outcome=%s %0d", names_o[i], h_out[i])};   tot++; hit += (h_out[i]    > 0); end
        foreach (h_gap[i])    begin s = {s, $sformatf("\nCOVBIN gap=%s %0d",    names_g[i], h_gap[i])};    tot++; hit += (h_gap[i]    > 0); end
        foreach (h_alg_noise[a, n]) begin
            s = {s, $sformatf("\nCOVBIN alg_x_noise=%s/%s %0d", names_a[a], names_n[n], h_alg_noise[a][n])};
            tot++; hit += (h_alg_noise[a][n] > 0);
        end
        foreach (h_layers_noise[l, n]) begin
            s = {s, $sformatf("\nCOVBIN layers_x_noise=%s/%s %0d", names_l[l], names_n[n], h_layers_noise[l][n])};
            tot++; hit += (h_layers_noise[l][n] > 0);
        end
        pct = 100.0 * hit / tot;
        s = {$sformatf("functional coverage (bin counters): %0d / %0d bins hit = %0.1f %%", hit, tot, pct), s};
`ifndef VERILATOR
        s = {s, $sformatf("\ncovergroup get_inst_coverage() = %0.1f %%", cg.get_inst_coverage())};
`endif
        return s;
    endfunction
endclass
