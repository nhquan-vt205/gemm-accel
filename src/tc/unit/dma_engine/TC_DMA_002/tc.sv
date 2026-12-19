// Vplan TC_DMA_002: Read functional (FETCH, LOAD_A, LOAD_B, LOAD_BIAS; both banks; contiguous & strided).
task automatic run_tc();
  logic [31:0] untouched_sentinel;
  int          mism;

  untouched_sentinel = 32'h55AA_55AA;
  apply_reset(3, 1'b0);
  spm_clear_all(untouched_sentinel);
  set_axi_fixed(0, 0, 0, 0, 0, 0);

  // 1. FETCH (dst=3): 1x16, stride=64, 64B aligned, zero SPM writes
  run_rd_and_check(DST_DESC, 32'h0000_1000, 6'd1, 6'd16, 16'd64, 1'b0, 32'hF00D_0001, "FETCH_16W");

  // 2. LOAD_A (dst=0), bank 0 contiguous (M=8, K=16 -> rows=8, rwords=4, stride=16)
  run_rd_and_check(DST_A, 32'h0000_2000, 6'd8, 6'd4, 16'd16, 1'b0, 32'hA000_0001, "LOAD_A_B0_CONTIG");

  // Verify bank 1 of A is still untouched
  mism = 0;
  for (int i = 0; i < 256; i++)
    if (spm_a[1][i] !== untouched_sentinel) mism++;
  check_eq_int(0, mism, "BANK_ISOL_A1", "after LOAD_A bank 0", "corrupted_words");

  // 3. LOAD_A (dst=0), bank 1 strided (M=6, K=12 -> rows=6, rwords=3, stride=28)
  run_rd_and_check(DST_A, 32'h0000_3040, 6'd6, 6'd3, 16'd28, 1'b1, 32'hA001_0002, "LOAD_A_B1_STRIDE");

  // 4. LOAD_B (dst=1), bank 0 strided (K=12, N=20 -> rows=12, rwords=5, stride=32)
  run_rd_and_check(DST_B, 32'h0000_4080, 6'd12, 6'd5, 16'd32, 1'b0, 32'hB000_0003, "LOAD_B_B0_STRIDE");

  // 5. LOAD_B (dst=1), bank 1 contiguous max size (K=32, N=32 -> rows=32, rwords=8, stride=32)
  run_rd_and_check(DST_B, 32'h0000_5000, 6'd32, 6'd8, 16'd32, 1'b1, 32'hB001_0004, "LOAD_B_B1_MAX");

  // 6. LOAD_BIAS (dst=2), bank 0 (rows=1, rwords=12, stride=48) and bank 1 (rows=1, rwords=32, stride=128)
  run_rd_and_check(DST_BIAS, 32'h0000_6000, 6'd1, 6'd12, 16'd48, 1'b0, 32'hB1A5_0005, "LOAD_BIAS_B0_12");
  run_rd_and_check(DST_BIAS, 32'h0000_6400, 6'd1, 6'd32, 16'd128, 1'b1, 32'hB1A5_0006, "LOAD_BIAS_B1_32");

  // Verify bank 0 BIAS words 12..31 untouched
  mism = 0;
  for (int i = 12; i < 32; i++)
    if (spm_bias[0][i] !== untouched_sentinel) mism++;
  check_eq_int(0, mism, "BIAS_TAIL_SAFE", "bank 0 words 12..31", "corrupted_words");
endtask
