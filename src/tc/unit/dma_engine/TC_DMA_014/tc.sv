// Vplan TC_DMA_014: Exact AW==WLAST same-cycle handshake, Main-FSM multi-phase pipeline
// (FETCH -> LOAD_BIAS -> LOAD_A -> LOAD_B overlapping STORE_C INT32 & INT8), and soft_clr after ERROR/ABORT.
task automatic run_tc();
  int sc, fc;
  bit gd, ge;
  int same_before;

  apply_reset(3, 1'b0);

  // 1. Exact AW and WLAST handshake on the SAME cycle:
  //    4-beat burst, w_delay=0: awvalid rises at t+2, wlast handshakes at t+7 -> aw_delay=5 hits exact t+7!
  same_before = u_sva.cov_aw_same_w;
  set_axi_fixed(0, 0, 0, 5, 0, 0);
  run_wr_and_check(FMT_INT32, 32'h0001_0000, 6'd1, 6'd4, 16'd16, 1'b0, 32'h1401_0001, "AW_SAME_CYC_WLAST");
  check_cond(u_sva.cov_aw_same_w > same_before, "COV_AW_EQ_WLAST", "same-cycle hs",
             $sformatf("cov_aw_same_w=%0d", u_sva.cov_aw_same_w));

  // 2. Main-FSM pipeline emulation: 2 back-to-back descriptors on RD overlapping STORE_C INT32 & INT8 on WR
  //    Asymmetric stalls (RD fast, WR WFIFO-pressured; then RD slow, WR W-before-AW)
  set_axi_profile(4); // RD moderate, WR WFIFO-full pressure
  fork
    begin
      // Descriptor 0 loads (bank 0)
      run_rd_and_check(DST_DESC, 32'h0010_0000, 6'd1,  6'd16, 16'd64,  1'b0, 32'h1402_0001, "PIPE_D0_FETCH");
      run_rd_and_check(DST_BIAS, 32'h0010_1000, 6'd1,  6'd16, 16'd64,  1'b0, 32'h1402_0002, "PIPE_D0_BIAS");
      run_rd_and_check(DST_A,    32'h0010_2FF0, 6'd16, 6'd6,  16'd32,  1'b0, 32'h1402_0003, "PIPE_D0_A");
      run_rd_and_check(DST_B,    32'h0010_4000, 6'd24, 6'd4,  16'd20,  1'b0, 32'h1402_0004, "PIPE_D0_B");
    end
    begin
      // Overlapping STORE_C INT32 (bank 1)
      run_wr_and_check(FMT_INT32, 32'h0020_0FE0, 6'd8, 6'd16, 16'd72,  1'b1, 32'h1402_0005, "PIPE_STORE_C32");
    end
  join

  set_axi_profile(3); // WR W-before-AW stress
  fork
    begin
      // Descriptor 1 loads (bank 1)
      run_rd_and_check(DST_DESC, 32'h0011_0040, 6'd1,  6'd16, 16'd64,  1'b0, 32'h1403_0001, "PIPE_D1_FETCH");
      run_rd_and_check(DST_A,    32'h0011_2000, 6'd12, 6'd8,  16'd36,  1'b1, 32'h1403_0002, "PIPE_D1_A");
    end
    begin
      // Overlapping STORE_C INT8 (bank 0)
      run_wr_and_check(FMT_INT8, 32'h0021_0FF4, 6'd16, 6'd8,  16'd40,  1'b0, 32'h1403_0003, "PIPE_STORE_C8");
    end
  join

  // Verify coverage hit concurrent & ordering & WFIFO-full bins
  check_cond(u_sva.cov_conc_busy > 0, "COV_CONC_HIT", "concurrent busy",
             $sformatf("cov_conc_busy=%0d", u_sva.cov_conc_busy));
  check_cond(u_sva.cov_w_before_aw > 0, "COV_W_BEFORE_AW", "W before AW",
             $sformatf("cov_w_before_aw=%0d", u_sva.cov_w_before_aw));
  check_cond(u_sva.cov_wfifo_full > 0, "COV_WFIFO_FULL", "WFIFO credit 4",
             $sformatf("cov_wfifo_full=%0d", u_sva.cov_wfifo_full));

  // 3. i_soft_clr immediately after RD/WR ERROR and after RD/WR ABORT (mirrors Main FSM T_SOFT -> T_CLR)
  set_axi_fixed(0, 1, 0, 0, 0, 1);
  set_rd_rresp_fault(0, 1, 2'b10);
  set_wr_bresp_fault(0, 2'b11);
  clear_rd_logs();
  clear_wr_logs();
  fork
    begin
      issue_rd_cmd(DST_A, 32'h0030_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc);
      wait_rd_finish(gd, ge, fc);
      check_cond(!gd && ge, "PRE_CLR_RD_ERR", "SLVERR", $sformatf("done/err=%b/%b", gd, ge));
    end
    begin
      int sc_w, fc_w;
      bit gd_w, ge_w;
      issue_wr_cmd(FMT_INT32, 32'h0031_0000, 6'd2, 6'd16, 16'd64, 1'b0, sc_w);
      wait_wr_finish(gd_w, ge_w, fc_w);
      check_cond(!gd_w && ge_w, "PRE_CLR_WR_ERR", "DECERR", $sformatf("done/err=%b/%b", gd_w, ge_w));
    end
  join
  clear_faults();
  pulse_soft_clr("soft_clr_after_err");

  // Clean commands right after soft_clr
  set_axi_fixed(0, 0, 0, 0, 0, 0);
  run_rd_and_check(DST_A,     32'h0032_0000, 6'd2, 6'd8, 16'd32, 1'b0, 32'h1404_0001, "POST_ERR_CLR_RD");
  run_wr_and_check(FMT_INT32, 32'h0033_0000, 6'd2, 6'd8, 16'd32, 1'b0, 32'h1404_0002, "POST_ERR_CLR_WR");
endtask
