// Vplan TC_SPM_005: ping-pong. In every cycle of two 544-cycle phases all six ports
// are active: compute reads A, B, BIAS and writes C on bank b while the DMA writes
// A, B, BIAS and reads C on bank 1 - b. Phase 1 swaps the banks and reads what the
// DMA wrote in phase 0 (INT32 writes in phase 0, INT8 in phase 1).
task automatic run_tc();
  run_stim();
  expect_cov("all six ports in one cycle", u_sva.cov_all6, 1088);
  expect_cov("C INT8 writes bank 1", u_sva.cov_wr_c[1][1], 544);
endtask
