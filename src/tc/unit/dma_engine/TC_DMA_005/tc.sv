// Vplan TC_DMA_005: Exact cycle-accurate timing (Fig 6-1, Fig 7-1, Sec 6/7/8 throughput).
task automatic run_tc();
  int sc, fc;
  bit gd, ge;
  int cyc_ar_rise, cyc_aw_rise, cyc_w_first, cyc_w_last, cyc_b_hs;

  apply_reset(3, 1'b0);

  // =========================================================================
  // 1. Spec Figure 6-1: Read 4-beat burst, arready delayed 1 cyc, R gap 1 cyc
  //    t=0: i_rd_start
  //    t+1: arvalid=1, arready=0, o_rd_busy=1
  //    t+2: AR handshake
  //    t+4..t+7: 4 R beats & o_spm_wr_valid
  //    t+8: o_rd_done=1
  // =========================================================================
  set_axi_fixed(1, 1, 0, 0, 0, 0);
  for (int i = 0; i < 4; i++)
    dram_write_word(32'h0001_0000 + (32'(i) << 2), 32'h5000_0000 + i);
  clear_rd_logs();
  cyc_ar_rise = -1;

  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  fork
    begin
      while (cyc_ar_rise < 0) begin
        @(posedge clk);
        if (m_axi_arvalid) cyc_ar_rise = cyc;
      end
    end
    begin
      wait_rd_finish(gd, ge, fc);
    end
  join

  check_cond(gd && !ge, "FIG6_1_DONE", "4-beat RD", $sformatf("done/err=%b/%b", gd, ge));
  check_eq_int(1, cyc_ar_rise - sc,     "FIG6_1_AR_RISE", "t+1", "arvalid_rel_cyc");
  check_eq_int(2, ar_log[0].cycle - sc, "FIG6_1_AR_HS",   "t+2", "ar_hs_rel_cyc");
  check_eq_int(4, spm_wr_log.size(),    "FIG6_1_WR_CNT",  "4 beats", "spm_wr_cnt");
  if (spm_wr_log.size() == 4) begin
    check_eq_int(4, spm_wr_log[0].cycle - sc, "FIG6_1_BEAT0", "t+4", "beat0_rel_cyc");
    check_eq_int(7, spm_wr_log[3].cycle - sc, "FIG6_1_BEAT3", "t+7", "beat3_rel_cyc");
  end
  check_eq_int(8, fc - sc, "FIG6_1_RD_DONE", "t+8", "rd_done_rel_cyc");

  // =========================================================================
  // 2. Spec Figure 7-1: Write 4-beat burst, awready delayed 1 cyc, wready=1, b_delay=0
  //    t=0: i_wr_start
  //    t+2: awvalid=1 and first o_spm_rd_valid=1
  //    t+3: AW handshake
  //    t+4: first W beat (d0)
  //    t+7: last W beat (d3, wlast=1)
  //    t+8: B handshake
  //    t+10: o_wr_done=1
  // =========================================================================
  set_axi_fixed(0, 0, 0, 1, 0, 0);
  for (int i = 0; i < 4; i++)
    spm_c_write_word(1'b0, 10'(i), 32'h6000_0000 + i);
  clear_wr_logs();
  cyc_aw_rise = -1;
  cyc_w_first = -1;
  cyc_w_last  = -1;
  cyc_b_hs    = -1;

  issue_wr_cmd(FMT_INT32, 32'h0002_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  fork
    begin
      while (cyc_b_hs < 0) begin
        @(posedge clk);
        if (cyc_aw_rise < 0 && m_axi_awvalid) cyc_aw_rise = cyc;
        if (cyc_w_first < 0 && m_axi_wvalid && m_axi_wready) cyc_w_first = cyc;
        if (m_axi_wvalid && m_axi_wready && m_axi_wlast) cyc_w_last = cyc;
        if (m_axi_bvalid && m_axi_bready) cyc_b_hs = cyc;
      end
    end
    begin
      wait_wr_finish(gd, ge, fc);
    end
  join

  check_cond(gd && !ge, "FIG7_1_DONE", "4-beat WR", $sformatf("done/err=%b/%b", gd, ge));
  check_eq_int(2,  cyc_aw_rise - sc,     "FIG7_1_AW_RISE", "t+2",  "awvalid_rel_cyc");
  check_eq_int(3,  aw_log[0].cycle - sc, "FIG7_1_AW_HS",   "t+3",  "aw_hs_rel_cyc");
  check_eq_int(4,  spm_rd_log.size(),    "FIG7_1_RD_CNT",  "4 rd", "spm_rd_cnt");
  if (spm_rd_log.size() == 4)
    check_eq_int(2, spm_rd_log[0].cycle - sc, "FIG7_1_SPM_RD0", "t+2", "spm_rd0_rel_cyc");
  check_eq_int(4,  cyc_w_first - sc,     "FIG7_1_W_FIRST", "t+4",  "w0_rel_cyc");
  check_eq_int(7,  cyc_w_last - sc,      "FIG7_1_W_LAST",  "t+7",  "wlast_rel_cyc");
  check_eq_int(8,  cyc_b_hs - sc,        "FIG7_1_B_HS",    "t+8",  "b_hs_rel_cyc");
  check_eq_int(10, fc - sc,              "FIG7_1_WR_DONE", "t+10", "wr_done_rel_cyc");

  // =========================================================================
  // 3. Sustained 1 beat/cycle throughput on 16-beat burst (0-stall slave)
  // =========================================================================
  set_axi_fixed(0, 0, 0, 0, 0, 0);
  run_rd_and_check(DST_A, 32'h0003_0000, 6'd2, 6'd8, 16'd32, 1'b0, 32'h5500_0001, "TPUT_RD_16B");
  if (spm_wr_log.size() == 16)
    check_eq_int(15, spm_wr_log[15].cycle - spm_wr_log[0].cycle,
                 "TPUT_RD_1BPC", "16 beats 0-stall", "beat_span_cycles");

  run_wr_and_check(FMT_INT32, 32'h0004_0000, 6'd1, 6'd16, 16'd64, 1'b0, 32'h5500_0002, "TPUT_WR_16B");
  if (spm_rd_log.size() == 16)
    check_eq_int(15, spm_rd_log[15].cycle - spm_rd_log[0].cycle,
                 "TPUT_WR_1BPC", "16 beats 0-stall", "spm_rd_span_cycles");

  // =========================================================================
  // 4. Multi-burst inter-burst cadence (0-stall slave):
  //    RD: beat15 at cyc k -> next AR hs at cyc k+1 (1 cyc RD_ADDR)
  //    WR: B hs at cyc k -> next AW hs at cyc k+2 (1 cyc WR_NEXT + WR_BURST)
  // =========================================================================
  run_rd_and_check(DST_A, 32'h0005_0000, 6'd4, 6'd8, 16'd32, 1'b0, 32'h5500_0003, "CADENCE_RD_2B");
  if (ar_log.size() == 2 && spm_wr_log.size() == 32)
    check_eq_int(1, ar_log[1].cycle - spm_wr_log[15].cycle,
                 "CADENCE_RD_GAP", "1 cyc RD_ADDR", "ar2_minus_b1last");

  run_wr_and_check(FMT_INT32, 32'h0006_0000, 6'd2, 6'd16, 16'd64, 1'b0, 32'h5500_0004, "CADENCE_WR_2B");
  if (aw_log.size() == 2)
    check_eq_int(20, aw_log[1].cycle - aw_log[0].cycle,
                 "CADENCE_WR_GAP", "16 beats + WFIFO lat + B + WR_NEXT", "aw2_minus_aw1");
endtask
