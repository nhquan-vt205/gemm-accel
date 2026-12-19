// Vplan TC_SPM_008: D-12 port arbitration. Eight cycles with the DMA and the compute
// side on the same bank while COMPUTE (xc = 1 in stim.txt): five share a sub-bank
// (A, B, BIAS read vs DMA write; INT32 and INT8 C write vs DMA read), three only the
// bank. DMA wins: its write lands and its read returns the old word; the C write to
// the shared sub-bank is lost; the other sub-banks behave normally (read back after).
// The RTL AS-02 reports each cycle by design (run with +verilator+error+limit).
task automatic run_tc();
  run_stim();
  check_eq_int(8, u_sva.cov_xc, "coverage", tc_id, "AS-02 conflict cycles");
  check_eq_int(5, u_sva.cov_xc_sub, "coverage", tc_id, "shared sub-bank cycles");
endtask
