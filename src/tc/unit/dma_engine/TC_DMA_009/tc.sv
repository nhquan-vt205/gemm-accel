// Vplan TC_DMA_009: Write errors (bresp!=OKAY), stop at burst boundary, WFIFO clear & recovery.
task automatic run_tc();
  int sc, fc;
  bit gd, ge;

  apply_reset(3, 1'b0);
  set_axi_fixed(0, 0, 0, 1, 0, 1);

  // Fill SPM C with recognizable pattern
  for (int i = 0; i < 64; i++)
    spm_c_write_word(1'b0, 10'(i), 32'hEE00_0000 + i);

  // 1. SLVERR (2'b10) on burst 0 of a 3-burst (48-word) write -> stop after burst 0, o_wr_error=1
  clear_faults();
  set_wr_bresp_fault(0, 2'b10);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0001_0000, 6'd3, 6'd16, 16'd64, 1'b0, sc);
  wait_wr_finish(gd, ge, fc);

  check_cond(!gd && ge, "BRESP_SLVERR_B0", "b0 SLVERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, aw_log.size(), "BRESP_B0_NO_AW2", "stop after b0", "aw_cnt");

  // 2. DECERR (2'b11) on burst 1 of a 4-burst write -> burst 0 & 1 complete, burst 2 & 3 NOT issued
  clear_faults();
  set_wr_bresp_fault(1, 2'b11);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0002_0000, 6'd4, 6'd16, 16'd64, 1'b0, sc);
  wait_wr_finish(gd, ge, fc);

  check_cond(!gd && ge, "BRESP_DECERR_B1", "b1 DECERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(2, aw_log.size(), "BRESP_B1_NO_AW3", "stop after b1", "aw_cnt");

  // 3. EXOKAY (2'b01) on burst 0 -> also error (only OKAY=0 succeeds)
  clear_faults();
  set_wr_bresp_fault(0, 2'b01);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT8, 32'h0003_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
  wait_wr_finish(gd, ge, fc);

  check_cond(!gd && ge, "BRESP_EXOKAY_B0", "b0 EXOKAY", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, aw_log.size(), "BRESP_EXOKAY_AW", "stop after b0", "aw_cnt");

  // 4. Clean recovery immediately after errors: verifies WFIFO was cleared and has zero stale words
  clear_faults();
  set_axi_fixed(0, 0, 0, 0, 2, 0);
  run_wr_and_check(FMT_INT32, 32'h0004_0000, 6'd2, 6'd12, 16'd48, 1'b1, 32'h9999_0001, "REC_AFTER_WR_ERR");
endtask
