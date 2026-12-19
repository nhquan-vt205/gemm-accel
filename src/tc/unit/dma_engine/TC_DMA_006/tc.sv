// Vplan TC_DMA_006: AXI backpressure & ordering stress (W-before-AW, WREADY stall / WFIFO full,
// RVALID bubbles, ARREADY/BVALID stalls, and i_spm_wr_ready backpressure).
task automatic run_tc();
  apply_reset(3, 1'b0);

  // 1. W-before-AW: long AWREADY delay (20 cycles), WREADY=1 (all W beats finish BEFORE AW!)
  set_axi_fixed(0, 0, 0, 20, 0, 2);
  run_wr_and_check(FMT_INT32, 32'h0001_0000, 6'd2, 6'd12, 16'd48, 1'b0, 32'h6001_0001, "WR_W_BEFORE_AW");

  // 2. Heavy WREADY stalls (5 cycles per beat) -> fills WFIFO to depth 4, stresses credit control
  set_axi_fixed(0, 0, 0, 0, 5, 1);
  run_wr_and_check(FMT_INT8, 32'h0002_0000, 6'd4, 6'd6, 16'd32, 1'b1, 32'h6002_0002, "WR_WFIFO_FULL");

  // 3. Long ARREADY delay (8 cycles) + R latency (5) + R inter-beat bubbles (3)
  set_axi_fixed(8, 5, 3, 0, 0, 0);
  run_rd_and_check(DST_B, 32'h0003_0000, 6'd4, 6'd6, 16'd32, 1'b0, 32'h6003_0003, "RD_HEAVY_STALL");

  // 4. Long BVALID delay (12 cycles) across multiple bursts (checks max 1 outstanding AW)
  set_axi_fixed(0, 0, 0, 2, 1, 12);
  run_wr_and_check(FMT_INT32, 32'h0004_0FF0, 6'd3, 6'd10, 16'd40, 1'b0, 32'h6004_0004, "WR_LONG_B");

  // 5. Randomized AXI backpressure on both RD and WR
  set_axi_random(30, 40, 30, 40, 6);
  run_rd_and_check(DST_A, 32'h0005_0FE0, 6'd8, 6'd6, 16'd32, 1'b1, 32'h6005_0005, "RD_RAND_STALL");
  run_wr_and_check(FMT_INT32, 32'h0006_0FE0, 6'd6, 6'd10, 16'd48, 1'b1, 32'h6006_0006, "WR_RAND_STALL");

  // 6. i_spm_wr_ready backpressure (spec Sec 3/6: m_axi_rready = RD_DATA && i_spm_wr_ready)
  set_axi_fixed(1, 0, 0, 0, 0, 0);
  cfg_spm_wr_stall_en  = 1'b1;
  cfg_spm_wr_ready_pct = 45;
  run_rd_and_check(DST_A, 32'h0007_0000, 6'd4, 6'd8, 16'd32, 1'b0, 32'h6007_0007, "RD_SPM_BP_A");
  run_rd_and_check(DST_DESC, 32'h0008_0000, 6'd1, 6'd16, 16'd64, 1'b0, 32'h6008_0008, "RD_SPM_BP_DESC");
  cfg_spm_wr_stall_en  = 1'b0;
  @(posedge clk);
endtask
