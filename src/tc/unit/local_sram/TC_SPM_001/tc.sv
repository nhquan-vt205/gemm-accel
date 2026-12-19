// Vplan TC_SPM_001: basic flow on bank 0. DMA loads A, B (8 x 8) and BIAS (8),
// the array reads 8 A/B vectors, the VPU reads one bias vector and writes 8 INT32
// rows of C, the DMA reads the 64 C words back. Every read is checked 1 cycle later.
task automatic run_tc();
  run_stim();
  expect_cov("A reads bank 0", u_sva.cov_rd_a[0], 8);
  expect_cov("B reads bank 0", u_sva.cov_rd_b[0], 8);
  expect_cov("BIAS reads bank 0", u_sva.cov_rd_bias[0], 1);
  expect_cov("C INT32 writes bank 0", u_sva.cov_wr_c[0][0], 8);
  expect_cov("C words checked", n_chk_dr, 64);
endtask
