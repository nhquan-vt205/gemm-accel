// Vplan TC_SPM_004: C byte / word enables. INT8 rows with random masks over an
// INT32 background (bank 0), INT32 rows with partial and empty masks, INT8 rows on
// unwritten words of bank 1; the DMA reads every word. Masked-off bytes keep their value.
task automatic run_tc();
  run_stim();
  expect_cov("C INT8 writes bank 0", u_sva.cov_wr_c[1][0], 128);
  expect_cov("C INT8 writes bank 1", u_sva.cov_wr_c[1][1], 128);
  expect_cov("C partial masks", u_sva.cov_c_part, 100);
  expect_cov("C empty masks", u_sva.cov_c_zero, 2);
  expect_cov("C words checked", n_chk_dr, 1280);
endtask
