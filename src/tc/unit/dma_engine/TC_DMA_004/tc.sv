// Vplan TC_DMA_004: Burst splitting & 4 KiB boundary (spec Sec 5 examples + corners).
// Also run with PARAMS="MAX_BURST_BEATS=1" and PARAMS="MAX_BURST_BEATS=4" in pat.list.
task automatic run_tc();
  apply_reset(3, 1'b0);
  set_axi_fixed(0, 0, 0, 0, 0, 0);

  // Spec Example 1: LOAD_A M=32, K=32 contiguous (rows=32, rwords=8, lda=32), 4 KiB aligned
  // With MAX_BURST_BEATS=16 -> exactly 16 bursts of 16 beats
  run_rd_and_check(DST_A, 32'h0001_0000, 6'd32, 6'd8, 16'd32, 1'b0, 32'h4001_0001, "EX1_32x8_CONTIG");
  if (MAX_BURST_BEATS == 16)
    check_eq_int(16, ar_log.size(), "EX1_BURST_CNT", "MAX_BURST_BEATS=16", "ar_bursts");

  // Spec Example 2: LOAD_A M=32, K=32 strided (rows=32, rwords=8, lda=48), 4 KiB aligned
  // With MAX_BURST_BEATS=16 -> 32 bursts of 8 beats, no burst crosses gap
  run_rd_and_check(DST_A, 32'h0002_0000, 6'd32, 6'd8, 16'd48, 1'b1, 32'h4002_0002, "EX2_32x8_STRIDE");
  if (MAX_BURST_BEATS == 16)
    check_eq_int(32, ar_log.size(), "EX2_BURST_CNT", "MAX_BURST_BEATS=16", "ar_bursts");

  // Spec Example 3: base=0x0FF8, 256 words contiguous (rows=32, rwords=8, stride=32)
  // With MAX_BURST_BEATS=16 -> 2 + 15*16 + 14 = 17 bursts
  run_rd_and_check(DST_B, 32'h0003_0FF8, 6'd32, 6'd8, 16'd32, 1'b0, 32'h4003_0003, "EX3_RD_0FF8");
  if (MAX_BURST_BEATS == 16) begin
    check_eq_int(17, ar_log.size(), "EX3_RD_CNT", "base=0x0FF8", "ar_bursts");
    check_eq_int(2,  ar_log[0].beats, "EX3_RD_FIRST", "base=0x0FF8", "first_beats");
    check_eq_int(14, ar_log[16].beats, "EX3_RD_LAST", "base=0x0FF8", "last_beats");
  end

  // Same 0x0FF8 4 KiB crossing on Write channel
  run_wr_and_check(FMT_INT8, 32'h0004_0FF8, 6'd32, 6'd8, 16'd32, 1'b0, 32'h4004_0004, "EX3_WR_0FF8");
  if (MAX_BURST_BEATS == 16) begin
    check_eq_int(17, aw_log.size(), "EX3_WR_CNT", "base=0x0FF8", "aw_bursts");
    check_eq_int(2,  aw_log[0].beats, "EX3_WR_FIRST", "base=0x0FF8", "first_beats");
    check_eq_int(14, aw_log[16].beats, "EX3_WR_LAST", "base=0x0FF8", "last_beats");
  end

  // Corner: 1 word before 4 KiB boundary (0x0FFC) on both RD and WR
  run_rd_and_check(DST_BIAS, 32'h0005_0FFC, 6'd1, 6'd20, 16'd80, 1'b0, 32'h4005_0005, "CORNER_RD_0FFC");
  check_eq_int(1, ar_log[0].beats, "RD_0FFC_B0", "base=0x0FFC", "first_beats");

  // Corner: Exact 4 KiB fit (0x0FC0 + 16 beats = 0x1000, no premature split when MAX_BURST_BEATS >= 16)
  run_rd_and_check(DST_A, 32'h0005_4FC0, 6'd4, 6'd8, 16'd32, 1'b1, 32'h4005_1FC0, "EXACT_4K_FIT_RD");
  if (MAX_BURST_BEATS >= 16)
    check_eq_int(16, ar_log[0].beats, "EXACT_4K_RD_B0", "base=0x0FC0", "first_beats");
  run_wr_and_check(FMT_INT32, 32'h0005_8FC0, 6'd2, 6'd16, 16'd64, 1'b0, 32'h4005_2FC0, "EXACT_4K_FIT_WR");
  if (MAX_BURST_BEATS >= 16)
    check_eq_int(16, aw_log[0].beats, "EXACT_4K_WR_B0", "base=0x0FC0", "first_beats");

  run_wr_and_check(FMT_INT32, 32'h0006_0FFC, 6'd2, 6'd10, 16'd48, 1'b1, 32'h4006_0006, "CORNER_WR_0FFC");
  check_eq_int(1, aw_log[0].beats, "WR_0FFC_B0", "base=0x0FFC", "first_beats");

  // Corner: Strided row crossing 4 KiB mid-row (row 1 starts at 0x0FF0, 8 words -> split 4 + 4)
  run_wr_and_check(FMT_INT8, 32'h0007_0FC0, 6'd3, 6'd8, 16'd48, 1'b0, 32'h4007_0007, "STRIDE_MID_4K");

  // Corner: Single word (1x1) on RD and WR
  run_rd_and_check(DST_A, 32'h0008_0FFC, 6'd1, 6'd1, 16'd4, 1'b0, 32'h4008_0008, "SINGLE_WORD_RD");
  run_wr_and_check(FMT_INT32, 32'h0008_1FFC, 6'd1, 6'd1, 16'd4, 1'b1, 32'h4009_0009, "SINGLE_WORD_WR");

  // Corner: FETCH with current MAX_BURST_BEATS (tests D-31 when MAX_BURST_BEATS < 16)
  run_rd_and_check(DST_DESC, 32'h0009_0000, 6'd1, 6'd16, 16'd64, 1'b0, 32'h400A_000A, "FETCH_PARAM");
endtask
