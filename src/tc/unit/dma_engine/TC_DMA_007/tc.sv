// Vplan TC_DMA_007: Invalid command parameters (AS-10) & busy-start ignore (Sec 1, 3, 6, 7).
task automatic check_invalid_rd(
  input logic [1:0]  dst,
  input logic [31:0] base,
  input logic [5:0]  rows,
  input logic [5:0]  rwords,
  input logic [15:0] stride,
  input string       tag
);
  int sc, fc;
  bit gd, ge;
  string ctx;
  ctx = $sformatf("base=0x%08x rows=%0d rw=%0d st=%0d", base, rows, rwords, stride);

  clear_rd_logs();
  issue_rd_cmd(dst, base, rows, rwords, stride, 1'b0, sc);
  wait_rd_finish(gd, ge, fc, 20);

  check_cond(!gd && ge, tag, ctx, $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, fc - sc, {tag, ":CYC"}, ctx, "err_rel_cyc");
  check_eq_int(0, ar_log.size(), {tag, ":NO_AR"}, ctx, "ar_cnt");
  check_eq_int(0, spm_wr_log.size(), {tag, ":NO_SPM"}, ctx, "spm_wr_cnt");
  check_eq_int(0, desc_log.size(), {tag, ":NO_DESC"}, ctx, "desc_cnt");
endtask

task automatic check_invalid_wr(
  input logic        fmt,
  input logic [31:0] base,
  input logic [5:0]  rows,
  input logic [5:0]  rwords,
  input logic [15:0] stride,
  input string       tag
);
  int sc, fc;
  bit gd, ge;
  string ctx;
  ctx = $sformatf("base=0x%08x rows=%0d rw=%0d st=%0d", base, rows, rwords, stride);

  clear_wr_logs();
  issue_wr_cmd(fmt, base, rows, rwords, stride, 1'b0, sc);
  wait_wr_finish(gd, ge, fc, 20);

  check_cond(!gd && ge, tag, ctx, $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, fc - sc, {tag, ":CYC"}, ctx, "err_rel_cyc");
  check_eq_int(0, aw_log.size(), {tag, ":NO_AW"}, ctx, "aw_cnt");
  check_eq_int(0, spm_rd_log.size(), {tag, ":NO_SPM"}, ctx, "spm_rd_cnt");
endtask

task automatic run_tc();
  apply_reset(3, 1'b0);
  set_axi_fixed(0, 0, 0, 0, 0, 0);

  // 1. All 4 invalid conditions on Read channel
  check_invalid_rd(DST_A,    32'h0001_0000, 6'd0, 6'd4, 16'd16, "INV_RD_ROWS0");
  check_invalid_rd(DST_B,    32'h0001_0000, 6'd4, 6'd0, 16'd16, "INV_RD_RW0");
  check_invalid_rd(DST_A,    32'h0001_0000, 6'd4, 6'd4, 16'd17, "INV_RD_ST1");
  check_invalid_rd(DST_BIAS, 32'h0001_0000, 6'd1, 6'd4, 16'd18, "INV_RD_ST2");
  check_invalid_rd(DST_DESC, 32'h0001_0001, 6'd1, 6'd16, 16'd64, "INV_RD_BASE1");
  check_invalid_rd(DST_A,    32'h0001_0002, 6'd2, 6'd4, 16'd16, "INV_RD_BASE2");
  check_invalid_rd(DST_B,    32'h0001_0003, 6'd2, 6'd4, 16'd16, "INV_RD_BASE3");

  // 2. All 4 invalid conditions on Write channel
  check_invalid_wr(FMT_INT32, 32'h0002_0000, 6'd0, 6'd4, 16'd16, "INV_WR_ROWS0");
  check_invalid_wr(FMT_INT8,  32'h0002_0000, 6'd4, 6'd0, 16'd16, "INV_WR_RW0");
  check_invalid_wr(FMT_INT32, 32'h0002_0000, 6'd4, 6'd4, 16'd19, "INV_WR_ST3");
  check_invalid_wr(FMT_INT8,  32'h0002_0002, 6'd2, 6'd4, 16'd16, "INV_WR_BASE2");

  // 3. Recovery: valid commands succeed right after invalid ones
  run_rd_and_check(DST_A,     32'h0001_0000, 6'd2, 6'd4, 16'd16, 1'b0, 32'h7001_0001, "REC_AFTER_INV_RD");
  run_wr_and_check(FMT_INT32, 32'h0002_0000, 6'd2, 6'd4, 16'd16, 1'b0, 32'h7002_0002, "REC_AFTER_INV_WR");

  // 4. Start-while-busy must be ignored (RD & WR) without corrupting active command
  set_axi_fixed(3, 1, 0, 3, 1, 2);
  fork
    run_rd_and_check(DST_A, 32'h0003_0000, 6'd4, 6'd8, 16'd32, 1'b0, 32'h7003_0003, "BUSY_IGN_RD");
    begin
      step_cycles(4);
      check_cond(o_rd_busy, "RD_IS_BUSY", "before extra start", $sformatf("o_rd_busy=%b", o_rd_busy));
      // Pulse i_rd_start with invalid/different params while busy -> must be ignored!
      @(negedge clk); #1;
      i_rd_dst    = DST_DESC;
      i_rd_base   = 32'hDEAD_0003; // unaligned!
      i_rd_rows   = 6'd0;
      i_rd_rwords = 6'd0;
      i_rd_stride = 16'd3;
      i_rd_bank   = 1'b1;
      i_rd_start  = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_rd_start  = 1'b0;
    end
  join

  fork
    run_wr_and_check(FMT_INT8, 32'h0004_0000, 6'd4, 6'd8, 16'd32, 1'b1, 32'h7004_0004, "BUSY_IGN_WR");
    begin
      step_cycles(4);
      check_cond(o_wr_busy, "WR_IS_BUSY", "before extra start", $sformatf("o_wr_busy=%b", o_wr_busy));
      @(negedge clk); #1;
      i_wr_fmt    = FMT_INT32;
      i_wr_base   = 32'hBEEF_0001; // unaligned!
      i_wr_rows   = 6'd0;
      i_wr_rwords = 6'd0;
      i_wr_stride = 16'd1;
      i_wr_bank   = 1'b0;
      i_wr_start  = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_wr_start  = 1'b0;
    end
  join
endtask
