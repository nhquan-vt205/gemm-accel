// Vplan TC_SPM_007: bank sharing rules. With bias reads off (POST_EN = 0) the DMA
// loads BIAS into the compute BIAS bank (allowed, no AS-02); the next job reads it.
// A DMA write to bank 1 of A while B computes on bank 1 (and the reverse) is
// independent. AS-02 must not fire.
task automatic run_tc();
  run_stim();
  expect_cov("DMA BIAS write into compute BIAS bank", u_sva.cov_bias_share, 32);
  check_eq_int(0, u_sva.cov_xc, "coverage", tc_id, "AS-02 conflict cycles");
endtask
