// Vplan TC_DMA_013: Deep error & abort boundary corners (last-beat/last-burst error,
// 1-beat late rlast, beat-0 early rlast, compound errors, abort on IDLE/start, WR_RESP abort, exact rlast/bvalid abort).
task automatic run_tc();
  int sc, fc;
  bit gd, ge;

  apply_reset(3, 1'b0);
  set_axi_fixed(0, 1, 0, 0, 0, 2);

  for (int i = 0; i < 64; i++) begin
    dram_write_word(32'h0001_0000 + (32'(i) << 2), 32'hD130_0000 + i);
    spm_c_write_word(1'b0, 10'(i), 32'hD13C_0000 + i);
  end

  // 1. rresp = SLVERR on the EXACT LAST BEAT of the EXACT LAST BURST (burst 1, beat 15 of 2x16)
  clear_faults();
  set_rd_rresp_fault(1, 15, 2'b10);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "RRESP_LAST_BEAT", "b1 beat15 SLVERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(2,  ar_log.size(),     "RRESP_LAST_AR",  "both bursts issued", "ar_cnt");
  check_eq_int(32, spm_wr_log.size(), "RRESP_LAST_WR",  "all 32 beats written", "spm_wr_cnt");

  // 2. bresp = DECERR on the EXACT LAST BURST (burst 1 of 2x16)
  clear_faults();
  set_wr_bresp_fault(1, 2'b11);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0002_0000, 6'd2, 6'd16, 16'd64, 1'b0, sc);
  wait_wr_finish(gd, ge, fc);
  check_cond(!gd && ge, "BRESP_LAST_BURST", "b1 DECERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(2, aw_log.size(), "BRESP_LAST_AW", "both bursts issued", "aw_cnt");

  // 3. Late RLAST on a 1-BEAT burst (exp=1, rlast=0 on beat 0, rlast=1 on beat 2 -> 2 extra beats discarded)
  spm_clear_all(32'hCCCC_CCCC);
  clear_faults();
  set_rd_rlast_fault(0, 2);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd1, 6'd1, 16'd4, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "LATE_RLAST_1B", "exp=1 rlast at beat 2", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, spm_wr_log.size(), "LATE_1B_WR_CNT", "only 1 beat written", "spm_wr_cnt");
  check_eq32(32'hCCCC_CCCC, spm_a[0][1], "LATE_1B_NO_OVR", "addr 1 untouched", "spm_a[0][1]");

  // 4. Early RLAST on BEAT 0 of an 8-beat burst (exp=8, rlast=1 on beat 0)
  clear_faults();
  set_rd_rlast_fault(0, 0);
  clear_rd_logs();
  issue_rd_cmd(DST_B, 32'h0001_0000, 6'd2, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "EARLY_RLAST_B0", "exp=16 rlast at beat 0", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(),     "EARLY_B0_AR", "no 2nd AR", "ar_cnt");
  check_eq_int(1, spm_wr_log.size(), "EARLY_B0_WR", "only beat 0 written", "spm_wr_cnt");

  // 5. Compound error: rresp=SLVERR + early rlast, and rresp=DECERR + late rlast
  clear_faults();
  set_rd_rresp_fault(0, 1, 2'b10);
  set_rd_rlast_fault(0, 2);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd2, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "COMPOUND_ERR_EARLY", "SLVERR + early rlast", $sformatf("done/err=%b/%b", gd, ge));
  check_eq_int(3, spm_wr_log.size(), "COMPOUND_EARLY_WR", "3 beats", "spm_wr_cnt");

  clear_faults();
  set_rd_rresp_fault(0, 2, 2'b11);
  set_rd_rlast_fault(0, 18);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_finish(gd, ge, fc);
  check_cond(!gd && ge, "COMPOUND_ERR_LATE", "DECERR + late rlast", $sformatf("done/err=%b/%b", gd, ge));
  check_eq_int(16, spm_wr_log.size(), "COMPOUND_LATE_WR", "16 beats (extra discarded)", "spm_wr_cnt");
  clear_faults();

  // 6. Abort held during IDLE and exact START cycle, then dropped at t+1 -> MUST NOT abort!
  //    Spec Table 6-1 & 7-1: at IDLE on start, abort_seen <= 0.
  @(negedge clk); #1;
  i_rd_abort = 1'b1;
  i_wr_abort = 1'b1;
  step_cycles(2);
  clear_rd_logs();
  clear_wr_logs();
  fork
    begin
      @(negedge clk); #1;
      i_rd_dst = DST_A; i_rd_base = 32'h0001_0000; i_rd_rows = 6'd4;
      i_rd_rwords = 6'd8; i_rd_stride = 16'd32; i_rd_bank = 1'b0;
      i_rd_start = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_rd_start = 1'b0;
      i_rd_abort = 1'b0; // dropped immediately after start cycle
      wait_rd_finish(gd, ge, fc);
      check_cond(gd && !ge, "RD_ABT_ON_START_DONE", "abort cleared on start", $sformatf("done/err=%b/%b", gd, ge));
      check_eq_int(2, ar_log.size(), "RD_ABT_ON_START_AR", "all 2 bursts completed", "ar_cnt");
    end
    begin
      int sc_w, fc_w;
      bit gd_w, ge_w;
      @(negedge clk); #1;
      i_wr_fmt = FMT_INT32; i_wr_base = 32'h0003_0000; i_wr_rows = 6'd2;
      i_wr_rwords = 6'd16; i_wr_stride = 16'd64; i_wr_bank = 1'b0;
      i_wr_start = 1'b1;
      @(posedge clk);
      sc_w = cyc;
      @(negedge clk); #1;
      i_wr_start = 1'b0;
      i_wr_abort = 1'b0;
      wait_wr_finish(gd_w, ge_w, fc_w);
      check_cond(gd_w && !ge_w, "WR_ABT_ON_START_DONE", "abort cleared on start", $sformatf("done/err=%b/%b", gd_w, ge_w));
      check_eq_int(2, aw_log.size(), "WR_ABT_ON_START_AW", "all 2 bursts completed", "aw_cnt");
    end
  join

  // 7. WR abort during WR_RESP (while waiting for long BVALID=8 cyc) of burst 0 of 3-burst write
  set_axi_fixed(0, 0, 0, 0, 0, 8);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0004_0000, 6'd3, 6'd16, 16'd64, 1'b0, sc);
  fork
    begin
      // Wait until WLAST of burst 0 handshakes, then assert abort during WR_RESP!
      wait (m_axi_wvalid === 1'b1 && m_axi_wlast === 1'b1 && m_axi_wready === 1'b1);
      @(posedge clk);
      @(negedge clk); #1;
      i_wr_abort = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_wr_abort = 1'b0;
    end
    begin
      wait_wr_finish(gd, ge, fc);
    end
  join
  check_cond(gd && !ge, "WR_ABT_IN_RESP", "1-cyc pulse in WR_RESP", $sformatf("done/err=%b/%b", gd, ge));
  check_eq_int(1, aw_log.size(), "WR_ABT_RESP_AW", "stopped before b1", "aw_cnt");

  // 8. RD abort pulsed on exact RLAST cycle of burst 0 of a 3-burst read
  set_axi_fixed(0, 1, 0, 0, 0, 0);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd6, 6'd8, 16'd32, 1'b0, sc);
  fork
    begin
      wait (m_axi_rvalid === 1'b1 && m_axi_rlast === 1'b1);
      #1;
      i_rd_abort = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_rd_abort = 1'b0;
    end
    begin
      wait_rd_finish(gd, ge, fc);
    end
  join
  check_cond(gd && !ge, "RD_ABT_ON_RLAST", "abort at b0 rlast", $sformatf("done/err=%b/%b", gd, ge));
  check_cond(ar_log.size() >= 1 && ar_log.size() <= 2, "RD_ABT_RLAST_AR", "aborted before b2",
             $sformatf("ar_cnt=%0d (exp 1 or 2 < 3)", ar_log.size()));

  // 9. Clean recovery after all boundary errors & aborts
  set_axi_fixed(0, 0, 0, 0, 0, 0);
  run_rd_and_check(DST_A,     32'h0005_0000, 6'd4, 6'd8, 16'd32, 1'b1, 32'hD13F_0001, "REC13_RD");
  run_wr_and_check(FMT_INT32, 32'h0006_0000, 6'd2, 6'd16, 16'd64, 1'b1, 32'hD13F_0002, "REC13_WR");
endtask
