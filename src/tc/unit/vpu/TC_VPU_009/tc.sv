// Vplan TC_VPU_009: Back-to-back sequential jobs switching modes without reset:
//   POST=1/RELU=1 -> POST=0 -> POST=1/RELU=0 -> POST=1/RELU=1
// Tests earliest legal config switch at D_last + LAT + 1 (AS-04 boundary) and
// verifies zero state leakage after heavy saturation.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic;

  apply_reset(3, 1'b1);

  // ---------------------------------------------------------------------------
  // 1. Kiểm biên AS-04 chính xác: đổi cấu hình NGAY tại chu kỳ D_last + LAT + 1
  //    (chu kỳ đầu tiên sau khi o_c_wr_en của đoạn cuối hạ về 0)
  // ---------------------------------------------------------------------------
  bias_clear_all(32'd0);
  for (int j = 0; j < 8; j++) bias_set(j, 32'h7FFF_0000); // Ép bão hòa +127 nặng ở job 1

  // Job 1: POST_EN=1, RELU_EN=1, M0=2^31-1, sh=0 -> mọi lane bão hòa +127
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'h7FFF_FFFF;
  cfg.sh      = 5'd0;
  set_cfg(cfg);
  clear_vpu_logs();
  for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'sd10000;
  drive_segment(5'd0, 5'd0, 8'hFF, seg_data, ic);
  // Chờ ĐÚNG LAT = 4 chu kỳ idle -> tại posedge thứ 4 của drive_idle_cycles, o_c_wr_en=1 được lấy mẫu
  // Đợi #1 sau posedge để BFM hoàn tất ghi wr_log; ngay negedge sau đó (D + 5) được phép đổi cấu hình!
  drive_idle_cycles(LAT);
  #1;
  check_segment_logs(cfg, "B2B_J1_SAT_POS");

  // Job 2 ngay lập tức tại D+5: chuyển sang POST_EN=0 (bypass)
  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b0;
  cfg.m0      = 32'd0;
  cfg.sh      = 5'd0;
  set_cfg(cfg);
  clear_vpu_logs();
  for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'hCAFE_0000 | 32'(c);
  drive_segment(5'd1, 5'd0, 8'hFF, seg_data, ic);
  drive_idle_cycles(LAT);
  #1;
  check_segment_logs(cfg, "B2B_J2_BYPASS");

  // Job 3 ngay lập tức: chuyển sang POST_EN=1, RELU_EN=0, bão hòa âm -128
  for (int j = 0; j < 8; j++) bias_set(j, -32'sd100000);
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b0;
  cfg.m0      = 32'h7FFF_FFFF;
  cfg.sh      = 5'd1;
  set_cfg(cfg);
  clear_vpu_logs();
  for (int c = 0; c < P; c++) seg_data[32*c +: 32] = -32'sd500000;
  drive_segment(5'd2, 5'd0, 8'hFF, seg_data, ic);
  drive_idle_cycles(LAT);
  #1;
  check_segment_logs(cfg, "B2B_J3_SAT_NEG");

  // Job 4 ngay lập tức: chuyển sang POST_EN=1, RELU_EN=1, miền thường
  for (int j = 0; j < 8; j++) bias_set(j, 32'((j - 3) * 120));
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  set_cfg(cfg);
  clear_vpu_logs();
  for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'((c - 4) * 300);
  drive_segment(5'd3, 5'd0, 8'hFF, seg_data, ic);
  drive_idle_cycles(LAT + 1);
  check_segment_logs(cfg, "B2B_J4_NORMAL");

  // ---------------------------------------------------------------------------
  // 2. Chuỗi 6 job ma trận đầy đủ liên tiếp không qua reset, đổi kích thước/chế độ/M0/sh/bias
  // ---------------------------------------------------------------------------
  cfg.post_en = 1'b1; cfg.relu_en = 1'b1; cfg.m0 = 32'd1717986918; cfg.sh = 5'd5;
  run_matrix_job_and_check(16, 16,  8, cfg, 0, 32'h9009_0001, "SEQ_JOB_1");

  cfg.post_en = 1'b0; cfg.relu_en = 1'b1; cfg.m0 = 32'h8000_0000;  cfg.sh = 5'd31;
  run_matrix_job_and_check(10, 12,  8, cfg, 0, 32'h9009_0002, "SEQ_JOB_2");

  cfg.post_en = 1'b1; cfg.relu_en = 1'b0; cfg.m0 = -32'd1431655765; cfg.sh = 5'd12;
  run_matrix_job_and_check(21, 28, 12, cfg, 1, 32'h9009_0003, "SEQ_JOB_3");

  cfg.post_en = 1'b1; cfg.relu_en = 1'b1; cfg.m0 = 32'h4000_0000;  cfg.sh = 5'd0;
  run_matrix_job_and_check( 5,  4,  4, cfg, 2, 32'h9009_0004, "SEQ_JOB_4", 1'b1);

  cfg.post_en = 1'b0; cfg.relu_en = 1'b0; cfg.m0 = 32'd1;          cfg.sh = 5'd15;
  run_matrix_job_and_check( 8, 24,  8, cfg, 0, 32'h9009_0005, "SEQ_JOB_5");

  cfg.post_en = 1'b1; cfg.relu_en = 1'b0; cfg.m0 = 32'h8000_0000;  cfg.sh = 5'd0;
  run_matrix_job_and_check( 9, 20,  8, cfg, 0, 32'h9009_0006, "SEQ_JOB_6", 1'b1);
endtask
