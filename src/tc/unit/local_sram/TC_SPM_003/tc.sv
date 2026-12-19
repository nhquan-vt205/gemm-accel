// Vplan TC_SPM_003: full C map in INT32. The VPU writes every row segment
// (32 rows x 4 j0, full mask) of bank 0, the DMA reads all 1024 words; same for bank 1.
task automatic run_tc();
  run_stim();
  for (int b = 0; b < 2; b++) begin
    expect_cov($sformatf("C INT32 writes bank %0d", b), u_sva.cov_wr_c[0][b], 128);
    expect_cov($sformatf("DMA C reads bank %0d", b), u_sva.cov_dr[b], 1024);
  end
  expect_cov("C words checked", n_chk_dr, 2048);
endtask
