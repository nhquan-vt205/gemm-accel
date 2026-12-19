// Vplan TC_DMA_003: Write functional (STORE_C INT32 & INT8; both banks; contiguous & strided; gap safety).
task automatic run_tc();
  apply_reset(3, 1'b0);
  spm_clear_all(32'h33CC_33CC);
  set_axi_fixed(0, 0, 0, 0, 0, 0);

  // 1. STORE_C INT32 (fmt=0), bank 0 contiguous (M=5, N=12 -> rows=5, rwords=12, stride=48)
  run_wr_and_check(FMT_INT32, 32'h0001_0000, 6'd5, 6'd12, 16'd48, 1'b0, 32'hC320_0001, "WR_C32_B0_CONTIG");

  // 2. STORE_C INT32 (fmt=0), bank 1 strided (M=7, N=8 -> rows=7, rwords=8, stride=64, 32B gap/row)
  run_wr_and_check(FMT_INT32, 32'h0001_2010, 6'd7, 6'd8, 16'd64, 1'b1, 32'hC321_0002, "WR_C32_B1_STRIDE");

  // 3. STORE_C INT8 (fmt=1), bank 0 contiguous (M=11, N=20 -> rows=11, rwords=5, stride=20)
  run_wr_and_check(FMT_INT8, 32'h0001_4000, 6'd11, 6'd5, 16'd20, 1'b0, 32'hC800_0003, "WR_C8_B0_CONTIG");

  // 4. STORE_C INT8 (fmt=1), bank 1 strided (M=9, N=12 -> rows=9, rwords=3, stride=24, 12B gap/row)
  run_wr_and_check(FMT_INT8, 32'h0001_6020, 6'd9, 6'd3, 16'd24, 1'b1, 32'hC801_0004, "WR_C8_B1_STRIDE");

  // 5. STORE_C INT32 max 32x32 contiguous (1024 words)
  run_wr_and_check(FMT_INT32, 32'h0002_0000, 6'd32, 6'd32, 16'd128, 1'b0, 32'hC32F_0005, "WR_C32_MAX_1024W");
endtask
