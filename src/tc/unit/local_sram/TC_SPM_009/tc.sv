// Vplan TC_SPM_009: soft clear and reset. i_soft_clr in the cycle of a DMA read drops
// that rvalid, and clears nothing else (RAM, compute reads). rst_n low clears
// o_dr_rvalid at once (asynchronous) and ignores reads during reset; RAM content
// written before the reset is read back unchanged.
task automatic run_tc();
  run_stim();
  expect_cov("soft clear with a DMA read", u_sva.cov_clr_rd, 6);
  expect_cov("soft clear while rvalid", u_sva.cov_clr_rv, 4);
  expect_cov("resets", u_sva.cov_rst, 2);
  expect_cov("reset while rvalid", u_sva.cov_rst_rv, 2);
endtask
