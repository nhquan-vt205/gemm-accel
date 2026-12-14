// Vplan TC_VPU_003: Bypass mode (POST_EN=0): extreme INT32 values, i_relu_en={0,1},
// poison on i_bias_rd_data, full 32x32 matrix, verify o_bias_rd_en=0 always.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic;

  apply_reset(3, 1'b1);
  bias_poison_en = 1'b1;
  bias_clear_all(32'hDEAD_BEEF);

  // 1. Extreme INT32 values with POST_EN=0, RELU_EN=1, M0=-2^31, sh=31
  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'h8000_0000;
  cfg.sh      = 5'd31;
  set_cfg(cfg);
  c_sram_clear(C_SENTINEL);
  clear_vpu_logs();

  seg_data[32*0 +: 32] = 32'h8000_0000; // -2^31
  seg_data[32*1 +: 32] = 32'h7FFF_FFFF; // +2^31 - 1
  seg_data[32*2 +: 32] = 32'h0000_0000; // 0
  seg_data[32*3 +: 32] = 32'hFFFF_FFFF; // -1
  seg_data[32*4 +: 32] = 32'h0000_0001; // +1
  seg_data[32*5 +: 32] = 32'hA5A5_5A5A;
  seg_data[32*6 +: 32] = 32'h5A5A_A5A5;
  seg_data[32*7 +: 32] = 32'h1234_5678;
  drive_segment(5'd0, 5'd0, 8'hFF, seg_data, ic);

  // Đảo mẫu bit trên tất cả các lane cho cột j0 = 8, 16, 24
  for (int j0 = 8; j0 < 32; j0 += 8) begin
    for (int c = 0; c < P; c++) begin
      seg_data[32*c +: 32] = ~seg_data[32*c +: 32] ^ (32'(j0 + c) << 24);
    end
    drive_segment(5'(j0 >> 3), 5'(j0), 8'hFF, seg_data, ic);
  end
  finish_stream(2);
  check_segment_logs(cfg, "BYPASS_EXTREME_RELU1");

  // 2. Full 32x32 matrix in bypass mode (POST_EN=0, RELU_EN=0) with wide 32-bit values
  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b0;
  cfg.m0      = 32'h7FFF_FFFF;
  cfg.sh      = 5'd0;
  run_matrix_job_and_check(32, 32, 32, cfg, 0, 32'h3003_ABCD, "BYPASS_FULL_32X32", 1'b1);

  // 3. Partial tile 13x20 in bypass mode (POST_EN=0, RELU_EN=1) with random gaps
  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b1;
  run_matrix_job_and_check(13, 20, 12, cfg, 2, 32'h3003_EF01, "BYPASS_PARTIAL_13X20", 1'b1);
endtask
