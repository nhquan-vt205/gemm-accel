// Vplan TC_DMA_011: Full-duplex concurrent Read + Write (channel independence, stalls, isolated abort/error).
task automatic run_tc();
  int sc_rd, fc_rd, sc_wr, fc_wr;
  bit gd_rd, ge_rd, gd_wr, ge_wr;

  apply_reset(3, 1'b0);

  // 1. Concurrent LOAD_A (strided, 4KiB crossing) + STORE_C INT32 (strided, 4KiB crossing) with random stalls
  set_axi_random(55, 65, 55, 65, 5);
  fork
    run_rd_and_check(DST_A,     32'h0001_0FE0, 6'd12, 6'd8, 16'd40, 1'b0, 32'hC100_0001, "CONC1_LOAD_A");
    run_wr_and_check(FMT_INT32, 32'h0002_0FD0, 6'd8,  6'd12, 16'd56, 1'b1, 32'hC100_0002, "CONC1_STORE_C32");
  join

  // 2. Concurrent FETCH + LOAD_BIAS + LOAD_B back-to-back on Read while large STORE_C INT8 runs on Write
  set_axi_random(60, 70, 50, 60, 4);
  fork
    begin
      run_rd_and_check(DST_DESC, 32'h0003_0000, 6'd1,  6'd16, 16'd64, 1'b0, 32'hC200_0001, "CONC2_FETCH");
      run_rd_and_check(DST_BIAS, 32'h0003_1000, 6'd1,  6'd24, 16'd96, 1'b1, 32'hC200_0002, "CONC2_BIAS");
      run_rd_and_check(DST_B,    32'h0003_2000, 6'd16, 6'd6,  16'd32, 1'b0, 32'hC200_0003, "CONC2_LOAD_B");
    end
    begin
      run_wr_and_check(FMT_INT8, 32'h0004_0FF0, 6'd24, 6'd8,  16'd40, 1'b0, 32'hC200_0004, "CONC2_STORE_C8");
    end
  join

  // 3. Error isolation: RD gets rresp SLVERR while WR runs cleanly to completion
  clear_faults();
  set_axi_random(65, 75, 65, 75, 3);
  set_rd_rresp_fault(0, 2, 2'b10);
  fork
    begin
      clear_rd_logs();
      issue_rd_cmd(DST_A, 32'h0005_0000, 6'd4, 6'd8, 16'd32, 1'b0, sc_rd);
      wait_rd_finish(gd_rd, ge_rd, fc_rd);
      check_cond(!gd_rd && ge_rd, "CONC3_RD_ERR", "RD SLVERR", $sformatf("done/err=%b/%b", gd_rd, ge_rd));
    end
    begin
      run_wr_and_check(FMT_INT32, 32'h0006_0000, 6'd4, 6'd8, 16'd32, 1'b1, 32'hC300_0001, "CONC3_WR_OK");
    end
  join
  clear_faults();

  // 4. Abort isolation: WR is aborted while RD runs cleanly to completion
  set_axi_random(65, 75, 60, 65, 3);
  fork
    begin
      run_rd_and_check(DST_B, 32'h0007_0000, 6'd8, 6'd8, 16'd32, 1'b1, 32'hC400_0001, "CONC4_RD_OK");
    end
    begin
      clear_wr_logs();
      issue_wr_cmd(FMT_INT32, 32'h0008_0000, 6'd6, 6'd16, 16'd64, 1'b0, sc_wr);
      fork
        begin
          step_cycles(6);
          @(negedge clk); #1;
          i_wr_abort = 1'b1;
        end
        begin
          wait_wr_finish(gd_wr, ge_wr, fc_wr);
        end
      join
      @(negedge clk); #1;
      i_wr_abort = 1'b0;
      check_cond(gd_wr && !ge_wr, "CONC4_WR_ABT", "WR abort solo", $sformatf("done/err=%b/%b", gd_wr, ge_wr));
    end
  join
endtask
