// Vplan TC_DMA_001: Async reset, i_soft_clr when idle, mid-flight reset recovery.
task automatic run_tc();
  int sc_rd, sc_wr;

  // 1. Initial async reset & check all reset outputs before clock edge
  apply_reset(3, 1'b1);
  check_cond(!o_rd_busy && !o_wr_busy, "post_reset", "rst_n=1",
             $sformatf("busy exp=0,0 act=%b,%b", o_rd_busy, o_wr_busy));

  // 2. Soft clear while idle: must stay idle with no done/error pulses
  pulse_soft_clr("soft_clr_idle");

  // 3. Start both channels with heavy stalls, then assert async rst_n mid-flight
  set_axi_fixed(10, 4, 2, 10, 4, 4);
  issue_rd_cmd(DST_A, 32'h0001_0000, 6'd8, 6'd8, 16'd32, 1'b0, sc_rd);
  issue_wr_cmd(FMT_INT32, 32'h0002_0000, 6'd8, 6'd8, 16'd32, 1'b0, sc_wr);
  step_cycles(4);
  check_cond(o_rd_busy && o_wr_busy, "mid_flight", "before rst_n=0",
             $sformatf("busy exp=1,1 act=%b,%b", o_rd_busy, o_wr_busy));

  // Async reset mid-flight: must clear outputs immediately before next posedge
  apply_reset(3, 1'b1);

  // 4. Verify clean recovery with both a read and a write command
  set_axi_fixed(0, 0, 0, 0, 0, 0);
  run_rd_and_check(DST_A, 32'h0001_0000, 6'd4, 6'd4, 16'd16, 1'b0, 32'h1111_0001, "REC_RD");
  run_wr_and_check(FMT_INT8, 32'h0002_0000, 6'd4, 6'd4, 16'd16, 1'b1, 32'h2222_0002, "REC_WR");

  // 5. Soft clear after completed transactions (channels idle) + follow-up command
  pulse_soft_clr("soft_clr_post");
  run_rd_and_check(DST_DESC, 32'h0003_0000, 6'd1, 6'd16, 16'd64, 1'b0, 32'h3333_0003, "POST_CLR_FETCH");
endtask
