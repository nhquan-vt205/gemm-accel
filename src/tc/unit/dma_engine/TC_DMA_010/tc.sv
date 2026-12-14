// Vplan TC_DMA_010: Abort handling (RD & WR, held level & 1-cycle pulse, solo->DONE, +err->ERROR, recovery).
task automatic run_tc();
  int sc, fc;
  bit gd, ge;

  apply_reset(3, 1'b0);

  // =========================================================================
  // 1. Read abort (held level) during burst 0 RD_DATA of a 4-burst (64-word) read
  //    Spec: burst 0 completes all 16 beats, NO burst 1 AR, ends with o_rd_done=1 (NOT error).
  // =========================================================================
  set_axi_fixed(2, 1, 0, 0, 0, 0);
  clear_faults();
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd8, 6'd8, 16'd32, 1'b0, sc);
  fork
    begin
      step_cycles(6); // inside burst 0 RD_DATA
      @(negedge clk); #1;
      i_rd_abort = 1'b1;
    end
    begin
      wait_rd_finish(gd, ge, fc);
    end
  join
  @(negedge clk); #1;
  i_rd_abort = 1'b0;

  check_cond(gd && !ge, "RD_ABT_SOLO", "held abort in b0", $sformatf("done/err exp=1/0 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "RD_ABT_AR_CNT", "only committed b0", "ar_cnt");
  check_eq_int(16, spm_wr_log.size(), "RD_ABT_BEATS", "b0 finished cleanly", "spm_wr_cnt");

  // =========================================================================
  // 2. Read abort 1-cycle PULSE during RD_ADDR (stalled arready) -> latched as abort_seen!
  //    Burst 0 was already committed at start, completes 16 beats, NO burst 1, done=1.
  // =========================================================================
  set_axi_fixed(6, 0, 0, 0, 0, 0);
  clear_rd_logs();
  issue_rd_cmd(DST_B, 32'h0002_0000, 6'd8, 6'd8, 16'd32, 1'b0, sc);
  fork
    begin
      step_cycles(2); // during RD_ADDR while stalled on arready
      @(negedge clk); #1;
      i_rd_abort = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_rd_abort = 1'b0; // drop after 1 cycle: must remain latched!
    end
    begin
      wait_rd_finish(gd, ge, fc);
    end
  join

  check_cond(gd && !ge, "RD_ABT_PULSE", "1-cyc pulse in RD_ADDR", $sformatf("done/err exp=1/0 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "RD_ABT_PULSE_AR", "latched abort stops b1", "ar_cnt");
  check_eq_int(16, spm_wr_log.size(), "RD_ABT_PULSE_WR", "b0 completed", "spm_wr_cnt");

  // =========================================================================
  // 3. Read abort + rresp error on committed burst -> MUST end with o_rd_error=1!
  // =========================================================================
  set_axi_fixed(1, 1, 0, 0, 0, 0);
  set_rd_rresp_fault(0, 5, 2'b10);
  clear_rd_logs();
  issue_rd_cmd(DST_A, 32'h0003_0000, 6'd8, 6'd8, 16'd32, 1'b0, sc);
  fork
    begin
      step_cycles(4);
      @(negedge clk); #1;
      i_rd_abort = 1'b1;
    end
    begin
      wait_rd_finish(gd, ge, fc);
    end
  join
  @(negedge clk); #1;
  i_rd_abort = 1'b0;
  clear_faults();

  check_cond(!gd && ge, "RD_ABT_PLUS_ERR", "abort + SLVERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, ar_log.size(), "RD_ABT_ERR_AR", "only b0", "ar_cnt");

  // =========================================================================
  // 4. Write abort (1-cycle pulse) during burst 0 WR_BURST of a 4-burst (64-word) write
  //    Spec: burst 0 completes all 16 W beats & B, NO burst 1 AW, ends with o_wr_done=1 (NOT error).
  // =========================================================================
  set_axi_fixed(0, 0, 0, 2, 1, 2);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0004_0000, 6'd4, 6'd16, 16'd64, 1'b0, sc);
  fork
    begin
      step_cycles(5); // inside burst 0 WR_BURST
      @(negedge clk); #1;
      i_wr_abort = 1'b1;
      @(posedge clk);
      @(negedge clk); #1;
      i_wr_abort = 1'b0; // 1-cycle pulse: must stay latched until WR_NEXT!
    end
    begin
      wait_wr_finish(gd, ge, fc);
    end
  join

  check_cond(gd && !ge, "WR_ABT_PULSE", "1-cyc pulse in WR_BURST", $sformatf("done/err exp=1/0 act=%b/%b", gd, ge));
  check_eq_int(1, aw_log.size(), "WR_ABT_AW_CNT", "only committed b0", "aw_cnt");
  check_eq_int(16, spm_rd_log.size(), "WR_ABT_SPM_RD", "b0 16 words read", "spm_rd_cnt");

  // =========================================================================
  // 5. Write abort + bresp error on committed burst -> MUST end with o_wr_error=1!
  // =========================================================================
  set_wr_bresp_fault(0, 2'b11);
  clear_wr_logs();
  issue_wr_cmd(FMT_INT32, 32'h0005_0000, 6'd4, 6'd16, 16'd64, 1'b0, sc);
  fork
    begin
      step_cycles(4);
      @(negedge clk); #1;
      i_wr_abort = 1'b1;
    end
    begin
      wait_wr_finish(gd, ge, fc);
    end
  join
  @(negedge clk); #1;
  i_wr_abort = 1'b0;
  clear_faults();

  check_cond(!gd && ge, "WR_ABT_PLUS_ERR", "abort + DECERR", $sformatf("done/err exp=0/1 act=%b/%b", gd, ge));
  check_eq_int(1, aw_log.size(), "WR_ABT_ERR_AW", "only b0", "aw_cnt");

  // =========================================================================
  // 6. Recovery: subsequent full multi-burst RD & WR run to completion (abort_seen cleared!)
  // =========================================================================
  set_axi_fixed(0, 0, 0, 0, 0, 0);
  run_rd_and_check(DST_A,     32'h0006_0000, 6'd6, 6'd8, 16'd32, 1'b1, 32'hAB00_0001, "REC_AFTER_RD_ABT");
  run_wr_and_check(FMT_INT32, 32'h0007_0000, 6'd4, 6'd16, 16'd64, 1'b1, 32'hAB00_0002, "REC_AFTER_WR_ABT");
endtask
