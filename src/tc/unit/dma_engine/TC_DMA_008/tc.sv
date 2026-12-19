// Vplan TC_DMA_008: Read errors (rresp!=OKAY, early rlast, late rlast on SRAM & FETCH, recovery).
task automatic run_tc();
  int sc, fc;
  bit gd, ge;
  logic [31:0] err_beat_data;

  apply_reset(3, 1'b0);
  set_axi_fixed(0, 1, 0, 0, 0, 0);

  // =========================================================================
  // 1. rresp = SLVERR (2'b10) on burst 0, beat 3 of a multi-burst (32-word = 2 bursts) read
  //    Spec: beat data STILL written to SRAM; burst finishes to rlast; NO 2nd AR; o_rd_error=1.
  // =========================================================================
  for (int i = 0; i < 32; i++)
    dram_write_word(32'h0001_0000 + (32'(i) << 2), 32'hE100_0000 + i);
  err_beat_data = 32'hE100_0003;
  spm_clear_all(32'hAAAA_AAAA);
  clear_faults();
  set_rd_rresp_fault(0, 3, 2'b10);
  clear_rd_logs();

  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);

  check_cond(!gd && ge, "RRESP_SLVERR", "b0 beat3", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "RRESP_NO_NEW_AR", "stop after b0", "ar_cnt");
  check_eq_int(16, spm_wr_log.size(), "RRESP_ALL_BEATS", "b0 16 beats", "spm_wr_cnt");
  check_eq32(err_beat_data, spm_a[0][3], "RRESP_BEAT_WRITTEN", "err beat stored in SPM", "spm_a[0][3]");

  // Also test DECERR (2'b11) and EXOKAY (2'b01) on burst 1
  clear_faults();
  set_rd_rresp_fault(1, 0, 2'b11);
  clear_rd_logs();
  issue_rd_cmd(DST_B, 32'h0001_0000, 6'd6, 6'd8, 16'd32, 1'b1, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "RRESP_DECERR", "b1 beat0", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(2, ar_log.size(), "DECERR_AR_CNT", "stop after b1", "ar_cnt");

  clear_faults();
  set_rd_rresp_fault(0, 0, 2'b01);
  clear_rd_logs();
  issue_rd_cmd(DST_BIAS, 32'h0001_0000, 6'd1, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "RRESP_EXOKAY", "b0 beat0", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));

  // =========================================================================
  // 2. Early RLAST: 2-burst command (16 + 16), rlast arrives at beat 4 (5th beat, got=5 < 16)
  //    Spec: burst ends on rlast, 5 beats written, NO 2nd AR, o_rd_error=1.
  // =========================================================================
  clear_faults();
  set_rd_rlast_fault(0, 4);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd4, 6'd8, 16'd32, 1'b1, sc);
  wait_rd_finish(gd, ge, fc);

  check_cond(!gd && ge, "EARLY_RLAST", "rlast at beat 4 of 16", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "EARLY_RLAST_AR", "no 2nd AR", "ar_cnt");
  check_eq_int(5, spm_wr_log.size(), "EARLY_RLAST_WR", "only 5 beats written", "spm_wr_cnt");

  // =========================================================================
  // 3. Late RLAST on SRAM load: 2-burst command (16 + 16), rlast arrives at beat 19 (4 extra beats)
  //    Spec: DMA keeps rready=1, absorbs extra beats WITHOUT writing SRAM, ends on rlast, no 2nd AR, error=1.
  // =========================================================================
  spm_clear_all(32'hBBBB_BBBB);
  clear_faults();
  set_rd_rlast_fault(0, 19);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);

  check_cond(!gd && ge, "LATE_RLAST_SPM", "rlast at beat 19 of 16", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "LATE_RLAST_AR", "no 2nd AR", "ar_cnt");
  check_eq_int(16, spm_wr_log.size(), "LATE_RLAST_DISCARD", "extra 4 beats not written", "spm_wr_cnt");
  check_eq32(32'hBBBB_BBBB, spm_a[0][16], "LATE_RLAST_NO_OVR", "spm_a[0][16] untouched", "spm_a[0][16]");

  // =========================================================================
  // 4. Late RLAST on FETCH (dst=3): rlast at beat 18 (3 extra beats) -> only 16 o_desc_valid pulses
  // =========================================================================
  clear_faults();
  set_rd_rlast_fault(0, 18);
  clear_rd_logs();
  issue_rd_cmd(DST_DESC, 32'h0001_0000, 6'd1, 6'd16, 16'd64, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);

  check_cond(!gd && ge, "LATE_RLAST_FETCH", "rlast at beat 18 of 16", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(16, desc_log.size(), "LATE_FETCH_CNT", "extra beats discarded", "desc_cnt");
  check_eq_int(0, spm_wr_log.size(), "LATE_FETCH_NOSPM", "zero spm writes", "spm_wr_cnt");

  // =========================================================================
  // 5. Clean recovery after all read errors
  // =========================================================================
  clear_faults();
  run_rd_and_check(DST_A, 32'h0002_0000, 6'd4, 6'd8, 16'd32, 1'b0, 32'h8888_0001, "REC_AFTER_RD_ERR");
endtask
