// Vplan TC_SPM_002: full A / B / BIAS map. DMA writes every word of both banks
// (random data), then the compute side reads every (i0, k), (k, j0) and j0 of
// bank 0, then of bank 1. Checks the sub-bank mapping and the byte / lane order.
task automatic run_tc();
  run_stim();
  for (int b = 0; b < 2; b++) begin
    expect_cov($sformatf("DMA A writes bank %0d", b), u_sva.cov_dw[0][b], 256);
    expect_cov($sformatf("DMA B writes bank %0d", b), u_sva.cov_dw[1][b], 256);
    expect_cov($sformatf("DMA BIAS writes bank %0d", b), u_sva.cov_dw[2][b], 32);
    expect_cov($sformatf("A reads bank %0d", b), u_sva.cov_rd_a[b], 128);
    expect_cov($sformatf("B reads bank %0d", b), u_sva.cov_rd_b[b], 128);
    expect_cov($sformatf("BIAS reads bank %0d", b), u_sva.cov_rd_bias[b], 4);
  end
endtask
