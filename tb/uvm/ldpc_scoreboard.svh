// -----------------------------------------------------------------------------
// ldpc_scoreboard.svh
//   For every frame: prints the input, what the DUT returned and what the
//   reference model expected (decoded bits, parity_ok, iterations used),
//   for any code rate (num_layers),
//   then two separate verdicts:
//     RESULT  : MATCH / MISMATCH   -- RTL agrees with the reference model
//               (this is the pass/fail check of the testbench)
//     OUTCOME : what the decoder achieved against the bits actually sent
//               RECOVERED        decoded == sent (and parity_ok = 1)
//               DETECTED FAIL    parity_ok = 0 (iteration limit reached)
//               UNDETECTED ERROR parity_ok = 1 but decoded != sent: the
//                                decoder found a different valid codeword
//               A zero syndrome only says the output is *a* codeword; it does
//               not prove it is the codeword that was sent.
//   Noiseless frames must also decode back to the sent bits in 1 iteration.
// -----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_sent)
`uvm_analysis_imp_decl(_mon)

class ldpc_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(ldpc_scoreboard)

    uvm_analysis_imp_sent #(ldpc_item, ldpc_scoreboard) sent_imp;   // from driver
    uvm_analysis_imp_mon  #(ldpc_item, ldpc_scoreboard) mon_imp;    // from monitor

    ldpc_item sent_q[$];
    int n_frames, n_match, n_mismatch, n_correct, n_early, iter_sum;
    int n_recovered, n_detected, n_undetected, n_info_ok_parity_fail;
    ldpc_coverage cov = new();
    int rate_frames [int], rate_correct [int];      // per num_layers

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sent_imp = new("sent_imp", this);
        mon_imp  = new("mon_imp",  this);
    endfunction

    function void write_sent(ldpc_item it);
        sent_q.push_back(it);
    endfunction

    function void write_mon(ldpc_item tr);
        ldpc_item        s;
        bit [K_INFO-1:0] exp_bits;
        bit              exp_ok, match, correct;
        int              exp_it, lim;
        string           res, ok_str, out_str;
        ldpc_coverage::outcome_e outcome;

        if (sent_q.size() == 0) begin
            `uvm_error("SB", "DUT produced a result but no frame was sent")
            return;
        end
        s = sent_q.pop_front();
        n_frames++;
        lim = (tr.max_iter == 0) ? 1 : tr.max_iter;

        // expected result from the reference model, using what was seen on the bus
        ldpc_ref_decode(tr.llr, tr.num_layers, tr.max_iter, tr.alg_sel, exp_bits, exp_ok, exp_it);

        match = (tr.decoded == exp_bits) && (tr.parity_ok == exp_ok) && (tr.iter_count == exp_it) &&
                (tr.llr == s.llr) && (tr.num_layers == s.num_layers) &&
                (tr.max_iter == s.max_iter) && (tr.alg_sel == s.alg_sel);
        correct = (tr.decoded == s.info);
        if (match)   begin n_match++;   res = "MATCH";    end
        else         begin n_mismatch++; res = "MISMATCH"; end
        if (correct) begin n_correct++; ok_str = "yes"; end
        else         ok_str = "no";
        if (tr.iter_count < lim) n_early++;
        if (correct && tr.parity_ok)       begin n_recovered++;  outcome = ldpc_coverage::RECOVERED;      out_str = "RECOVERED (decoded == sent, parity_ok = 1)"; end
        else if (!tr.parity_ok)            begin n_detected++;   outcome = ldpc_coverage::DETECTED_FAIL;  out_str = "DETECTED FAILURE (parity_ok = 0)"; end
        else                               begin n_undetected++; outcome = ldpc_coverage::UNDETECTED_ERR; out_str = "UNDETECTED ERROR (parity_ok = 1 but decoded != sent)"; end
        if (correct && !tr.parity_ok) n_info_ok_parity_fail++;
        cov.sample(s.num_layers, s.max_iter, s.alg_sel, int'(s.noise), tr.iter_count, outcome, s.gap_pct);
        iter_sum += tr.iter_count;
        rate_frames[s.num_layers]++;
        if (correct) rate_correct[s.num_layers]++;

        `uvm_info("SB", $sformatf({"\n---------------- Frame %0d ----------------",
                                   "\n  INPUT    : info sent = %03h (%b), noise = %s, bits flipped by noise = %0d",
                                   "\n             rows = %0d (rate %s), max_iter = %0d, algorithm = %s",
                                   "\n             LLRs = [%s]",
                                   "\n  DUT      : decoded   = %03h (%b), parity_ok = %0d, iterations = %0d",
                                   "\n  EXPECTED : decoded   = %03h (%b), parity_ok = %0d, iterations = %0d",
                                   "\n  RESULT   : %s   (RTL vs reference model)",
                                   "\n  OUTCOME  : %s"},
                                  n_frames, s.info, s.info, s.noise.name(), s.n_flips,
                                  s.num_layers, s.rate_str(), s.max_iter, s.alg_name(),
                                  s.llr_string(),
                                  tr.decoded, tr.decoded, tr.parity_ok, tr.iter_count,
                                  exp_bits, exp_bits, exp_ok, exp_it,
                                  res, out_str), UVM_LOW)

        if (!match)
            `uvm_error("SB", $sformatf("Frame %0d: DUT does not match expected result", n_frames))
        if (s.noise == NOISE_NONE && !(correct && tr.parity_ok && tr.iter_count == 1))
            `uvm_error("SB", $sformatf("Frame %0d: noiseless frame not decoded correctly in 1 iteration", n_frames))
    endfunction

    function void report_phase(uvm_phase phase);
        string t = "", c;
        real   pct;
        foreach (rate_frames[L])
            t = {t, $sformatf("\n    rows %2d (rate 12/%2d) : %3d frames, %3d decoded == sent",
                              L, n_tx(L), rate_frames[L], rate_correct.exists(L) ? rate_correct[L] : 0)};
        `uvm_info("SB", $sformatf({"\n================ SUMMARY ================",
                                   "\n  frames              : %0d",
                                   "\n  RTL vs reference model",
                                   "\n    MATCH             : %0d",
                                   "\n    MISMATCH          : %0d",
                                   "\n  Decoding outcome vs bits sent",
                                   "\n    recovered         : %0d",
                                   "\n    detected failure  : %0d   (parity_ok = 0; of these, info bits still right: %0d)",
                                   "\n    undetected error  : %0d   (valid codeword, but not the one sent)",
                                   "\n  stopped early       : %0d",
                                   "\n  average iterations  : %0.2f",
                                   "\n  per code rate       :%s",
                                   "\n========================================="},
                                  n_frames, n_match, n_mismatch, n_recovered, n_detected, n_info_ok_parity_fail, n_undetected, n_early,
                                  (n_frames > 0) ? real'(iter_sum) / n_frames : 0.0, t), UVM_NONE)
        c = cov.report(pct);
        `uvm_info("COV", {"\n", c}, UVM_NONE)
        if (n_frames == 0)      `uvm_error("SB", "no frames were checked")
        if (sent_q.size() != 0) `uvm_error("SB", $sformatf("%0d frames never completed", sent_q.size()))
    endfunction
endclass
