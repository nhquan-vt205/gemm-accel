// Vplan TC_VPU_008: Peak 1 seg/cycle throughput (128 consecutive segments = 32x32),
// sparse/alternating gap patterns (1-0-1-0, gaps 1..5), and exact Systolic Array drain
// schedule from Spec Table 6-2: (32,32,32)=534, (20,12,8)=66, (8,8,4)=26, (2,8,4)=20.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic;

  apply_reset(3, 1'b1);

  // ---------------------------------------------------------------------------
  // 1. Thông lượng đỉnh 1 đoạn/chu kỳ không khoảng trống: full 32x32 (128 đoạn liên tiếp)
  // ---------------------------------------------------------------------------
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b0;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  run_matrix_job_and_check(32, 32, 32, cfg, 0, 32'h8008_1111, "PEAK_128_POST1");

  // Kiểm lại độ liên tiếp hoàn toàn trên 128 đoạn: wr_log[127].cycle - wr_log[0].cycle == 127
  check_eq_int(127, wr_log[wr_log.size() - 1].cycle - wr_log[0].cycle,
               "peak_throughput_span", "128 consecutive segs", "cycle_span");

  // ---------------------------------------------------------------------------
  // 2. Mẫu khoảng trống xen kẽ (1-0-1-0 và gap tăng dần 1, 2, 3, 4, 5 chu kỳ)
  // ---------------------------------------------------------------------------
  c_sram_clear(C_SENTINEL);
  clear_vpu_logs();
  bias_clear_all(BIAS_POISON);
  for (int j = 0; j < 32; j++) bias_set(j, 32'((j - 16) * 250));
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'd1900000000;
  cfg.sh      = 5'd6;
  set_cfg(cfg);

  for (int s = 0; s < 24; s++) begin
    int gap;
    for (int c = 0; c < P; c++) begin
      seg_data[32*c +: 32] = gen_val_from_seed(32'h8008_2222, s, c, 1'b0);
    end
    drive_segment(5'(s % 32), 5'((s % 4) * 8), 8'hFF, seg_data, ic);
    gap = (s < 12) ? 1 : (1 + (s % 5));
    drive_idle_cycles(gap);
  end
  finish_stream(2);
  check_segment_logs(cfg, "SPARSE_GAPS");

  // ---------------------------------------------------------------------------
  // 3. Lịch xả chính xác của Systolic Array — đủ 4 kích thước Bảng 6-2 Spec VPU
  //    (32,32,32) -> 534 cyc; (20,12,8) -> 66 cyc; (8,8,4) -> 26 cyc; (2,8,4) -> 20 cyc
  //    Kiểm tương đương AS-07: tại chu kỳ pe_done = D_last + LAT + 1, pipeline rỗng hoàn toàn!
  // ---------------------------------------------------------------------------
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  run_matrix_job_and_check(32, 32, 32, cfg, 1, 32'h8008_3232, "ARR_32_32_32");
  run_matrix_job_and_check(20, 12,  8, cfg, 1, 32'h8008_2012, "ARR_20_12_8");
  run_matrix_job_and_check( 8,  8,  4, cfg, 1, 32'h8008_0808, "ARR_8_8_4");

  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b0;
  run_matrix_job_and_check( 2,  8,  4, cfg, 1, 32'h8008_0208, "ARR_2_8_4_P0");
endtask
