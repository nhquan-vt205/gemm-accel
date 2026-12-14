// Vplan TC_DMA_012: Addressing extremes (unsigned 16-bit max stride, high bit-31 base,
// min 1-word strided gap, 32x1 / 1x32), start on exact done/error cycle, and 0-idle back-to-back.
task automatic run_tc();
  int sc, fc;
  bit gd, ge;
  int ar_before, aw_before;

  apply_reset(3, 1'b0);
  set_axi_fixed(0, 0, 0, 0, 0, 0);

  // 1. Unsigned 16-bit stride with MSB=1 (16'h8000 and max 16'hFFFC = 65532)
  run_rd_and_check(DST_A,     32'h0001_0000, 6'd4, 6'd4, 16'hFFFC, 1'b0, 32'h1201_0001, "RD_STRIDE_FFFC");
  run_wr_and_check(FMT_INT8,  32'h0010_0000, 6'd4, 6'd4, 16'hFFFC, 1'b1, 32'h1201_0002, "WR_STRIDE_FFFC");
  run_rd_and_check(DST_B,     32'h0020_0FFC, 6'd3, 6'd6, 16'h8000, 1'b1, 32'h1201_0003, "RD_STRIDE_8000_4K");
  run_wr_and_check(FMT_INT32, 32'h0030_0FFC, 6'd3, 6'd6, 16'h8000, 1'b0, 32'h1201_0004, "WR_STRIDE_8000_4K");

  // 2. Minimum non-contiguous gap (stride == 4*rwords + 4, gap = 1 word) vs contiguous
  run_rd_and_check(DST_A,     32'h0040_0000, 6'd6, 6'd5, 16'd24, 1'b0, 32'h1202_0001, "RD_MIN_GAP_4B");
  run_wr_and_check(FMT_INT32, 32'h0041_0000, 6'd6, 6'd5, 16'd24, 1'b0, 32'h1202_0002, "WR_MIN_GAP_4B");

  // 3. High 32-bit addresses with bit[31] == 1 (tests unsigned 32-bit address arithmetic)
  run_rd_and_check(DST_A,     32'h8000_0000, 6'd4, 6'd8, 16'd32, 1'b0, 32'h1203_0001, "RD_HIGH_8000");
  run_wr_and_check(FMT_INT32, 32'h8001_0FF8, 6'd2, 6'd10, 16'd40, 1'b1, 32'h1203_0002, "WR_HIGH_8001_4K");
  run_rd_and_check(DST_B,     32'hFFFF_EFF8, 6'd4, 6'd8, 16'd32, 1'b1, 32'h1203_0003, "RD_HIGH_FFFF_4K");
  run_wr_and_check(FMT_INT8,  32'hFFFF_DFF8, 6'd4, 6'd8, 16'd32, 1'b0, 32'h1203_0004, "WR_HIGH_FFFF_4K");

  // 4. Extreme aspect ratios: 32x1 (strided & contiguous) and 1x32
  run_rd_and_check(DST_A,     32'h0050_0000, 6'd32, 6'd1, 16'd8,   1'b0, 32'h1204_0001, "RD_32x1_STRIDE");
  run_wr_and_check(FMT_INT8,  32'h0051_0000, 6'd32, 6'd1, 16'd4,   1'b0, 32'h1204_0002, "WR_32x1_CONTIG");
  run_wr_and_check(FMT_INT32, 32'h0052_0000, 6'd1,  6'd32, 16'd128, 1'b1, 32'h1204_0003, "WR_1x32_WIDE");

  // 5. Start pulsed on EXACT o_rd_done cycle (while o_rd_busy == 1) -> MUST be ignored!
  for (int i = 0; i < 4; i++)
    dram_write_word(32'h0060_0000 + (32'(i) << 2), 32'h6060_0000 + i);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0060_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  // Wait until the cycle BEFORE o_rd_done? Better: detect o_rd_done on negedge right after RD_DATA finishes
  wait (o_rd_done === 1'b1);
  // Drive i_rd_start=1 BEFORE posedge of the o_rd_done cycle (o_rd_busy is still 1!)
  #1;
  i_rd_dst    = DST_B;
  i_rd_base   = 32'h0061_0000;
  i_rd_rows   = 6'd1;
  i_rd_rwords = 6'd4;
  i_rd_stride = 16'd16;
  i_rd_bank   = 1'b1;
  i_rd_start  = 1'b1;
  @(posedge clk);
  ar_before = ar_log.size();
  @(negedge clk); #1;
  i_rd_start = 1'b0;
  check_cond(!o_rd_busy, "RD_START_ON_DONE", "start during RD_FIN",
             $sformatf("o_rd_busy exp=0 act=%b ar_cnt=%0d", o_rd_busy, ar_log.size()));
  step_cycles(3);
  check_eq_int(ar_before, ar_log.size(), "RD_FIN_IGN_NO_AR", "no extra AR", "ar_cnt");

  // 6. Start pulsed on EXACT o_wr_done cycle (while o_wr_busy == 1) -> MUST be ignored!
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0062_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  wait (o_wr_done === 1'b1);
  #1;
  i_wr_fmt    = FMT_INT8;
  i_wr_base   = 32'h0063_0000;
  i_wr_rows   = 6'd1;
  i_wr_rwords = 6'd4;
  i_wr_stride = 16'd16;
  i_wr_bank   = 1'b1;
  i_wr_start  = 1'b1;
  @(posedge clk);
  aw_before = aw_log.size();
  @(negedge clk); #1;
  i_wr_start = 1'b0;
  check_cond(!o_wr_busy, "WR_START_ON_DONE", "start during WR_FIN",
             $sformatf("o_wr_busy exp=0 act=%b aw_cnt=%0d", o_wr_busy, aw_log.size()));
  step_cycles(4);
  check_eq_int(aw_before, aw_log.size(), "WR_FIN_IGN_NO_AW", "no extra AW", "aw_cnt");

  // 7. Back-to-back 0-idle-cycle RD commands (after done AND after error)
  for (int i = 0; i < 8; i++) begin
    dram_write_word(32'h0070_0000 + (32'(i) << 2), 32'h7000_0000 + i);
    dram_write_word(32'h0071_0000 + (32'(i) << 2), 32'h7100_0000 + i);
  end
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0070_0000, 6'd1, 6'd8, 16'd32, 1'b0, sc);
  wait_rd_fin_pulse(gd, ge, fc);
  check_cond(gd && !ge, "B2B_RD1", "first cmd", $sformatf("done/err=%b/%b", gd, ge));
  // Immediately issue 2nd RD on the VERY FIRST idle cycle (negedge right after RD_FIN posedge)
  issue_rd_cmd(DST_B, 32'h0071_0000, 6'd1, 6'd8, 16'd32, 1'b1, sc);
  check_eq_int(1, sc - fc, "B2B_RD_0IDLE", "0 idle cycles", "start2_minus_fin1");
  wait_rd_fin_pulse(gd, ge, fc);
  check_cond(gd && !ge, "B2B_RD2", "second cmd", $sformatf("done/err=%b/%b", gd, ge));
  check_eq32(32'h7100_0007, spm_b[1][7], "B2B_RD2_DATA", "last word", "spm_b[1][7]");

  // Back-to-back 0-idle-cycle RD immediately after an INVALID (error) command
  issue_rd_cmd(DST_A, 32'h0070_0001, 6'd1, 6'd4, 16'd16, 1'b0, sc); // invalid base!
  wait_rd_fin_pulse(gd, ge, fc);
  check_cond(!gd && ge, "B2B_RD_ERR1", "invalid cmd", $sformatf("done/err=%b/%b", gd, ge));
  issue_rd_cmd(DST_A, 32'h0070_0000, 6'd1, 6'd4, 16'd16, 1'b1, sc);
  check_eq_int(1, sc - fc, "B2B_RD_POST_ERR", "0 idle after err", "start2_minus_err1");
  wait_rd_finish(gd, ge, fc);
  check_cond(gd && !ge, "B2B_RD_REC", "valid cmd after err", $sformatf("done/err=%b/%b", gd, ge));
  check_eq32(32'h7000_0003, spm_a[1][3], "B2B_RD_REC_DATA", "word 3", "spm_a[1][3]");

  // 8. Back-to-back 0-idle-cycle WR commands (after done AND after error)
  for (int i = 0; i < 4; i++) begin
    spm_c_write_word(1'b0, 10'(i), 32'h8000_0000 + i);
    spm_c_write_word(1'b1, 10'(i), 32'h8100_0000 + i);
  end
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0072_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  wait_wr_fin_pulse(gd, ge, fc);
  check_cond(gd && !ge, "B2B_WR1", "first wr", $sformatf("done/err=%b/%b", gd, ge));
  issue_wr_cmd(FMT_INT32, 32'h0073_0000, 6'd1, 6'd4, 16'd16, 1'b1, sc);
  check_eq_int(1, sc - fc, "B2B_WR_0IDLE", "0 idle cycles", "start2_minus_fin1");
  wait_wr_fin_pulse(gd, ge, fc);
  check_cond(gd && !ge, "B2B_WR2", "second wr", $sformatf("done/err=%b/%b", gd, ge));
  check_eq32(32'h8100_0003, dram_read_word(32'h0073_000C), "B2B_WR2_DATA", "word 3", "dram[0x7300C]");

  issue_wr_cmd(FMT_INT32, 32'h0074_0000, 6'd0, 6'd4, 16'd16, 1'b0, sc); // invalid rows=0!
  wait_wr_fin_pulse(gd, ge, fc);
  check_cond(!gd && ge, "B2B_WR_ERR1", "invalid wr", $sformatf("done/err=%b/%b", gd, ge));
  issue_wr_cmd(FMT_INT32, 32'h0074_0000, 6'd1, 6'd4, 16'd16, 1'b0, sc);
  check_eq_int(1, sc - fc, "B2B_WR_POST_ERR", "0 idle after err", "start2_minus_err1");
  wait_wr_finish(gd, ge, fc);
  check_cond(gd && !ge, "B2B_WR_REC", "valid wr after err", $sformatf("done/err=%b/%b", gd, ge));
  check_eq32(32'h8000_0003, dram_read_word(32'h0074_000C), "B2B_WR_REC_DATA", "word 3", "dram[0x7400C]");
endtask
