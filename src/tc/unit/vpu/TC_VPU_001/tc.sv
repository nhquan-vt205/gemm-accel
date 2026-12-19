// Vplan TC_VPU_001: Async rst_n (full pipeline), sync i_soft_clr (idle, 1..3 stages,
// full 4-stage pipeline with simultaneous o_c_wr_en=1 & i_row_valid=1), clean recovery.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic, wr_before, wr_after;

  // 1. Initial async reset & pre-posedge check
  apply_reset(3, 1'b1);
  check_cond(o_c_wr_en === 1'b0, "post_rst", "rst_n=1",
             $sformatf("o_c_wr_en exp=0 act=%b", o_c_wr_en));

  // 2. Soft clear while idle
  pulse_soft_clr("sclr_idle");
  clear_vpu_logs();
  drive_idle_cycles(LAT + 2);
  check_eq_int(0, wr_log.size(), "sclr_idle_quiet", "idle", "wr_log.size");

  // 3. Soft clear with 1, 2, 3 segments in flight (V1..V3) — all must be discarded
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b0;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  bias_clear_all(32'd0);
  for (int j = 0; j < 8; j++) bias_set(j, 32'(j * 10));
  set_cfg(cfg);

  for (int depth = 1; depth <= 3; depth++) begin
    clear_vpu_logs();
    for (int k = 0; k < depth; k++) begin
      for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'((k + 1) * 100 + c);
      drive_segment(5'(k), 5'd0, 8'hFF, seg_data, ic, 1'b0);
    end
    pulse_soft_clr($sformatf("sclr_depth_%0d", depth), 1'b0);
    drive_idle_cycles(LAT + 2);
    check_eq_int(0, wr_log.size(), $sformatf("sclr_discard_%0d", depth),
                 $sformatf("depth=%0d", depth), "wr_log.size");
  end

  // 4. Full pipeline (4 stages): at cycle D+4, o_c_wr_en==1 AND i_soft_clr==1 AND i_row_valid==1
  //    Spec 7.1: write already at V4 completes on that posedge; V1..V3 and incoming segment are discarded!
  clear_vpu_logs();
  for (int k = 0; k < 4; k++) begin
    for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'(1000 * (k + 1) + c);
    drive_segment(5'(k), 5'd0, 8'hFF, seg_data, ic, 1'b0);
  end
  // Now seg 0 is at V4 (o_c_wr_en == 1), seg 1..3 are in V3..V1
  pulse_soft_clr("sclr_full_with_vld", 1'b1, 5'd9, 5'd0, 8'hFF, '0);
  // Exactly 1 write (seg 0 from V4 on the soft_clr posedge) should have been recorded
  wr_before = wr_log.size();
  check_eq_int(1, wr_before, "sclr_v4_completes", "full pipe + soft_clr", "wr_log.size");
  if (wr_before >= 1) begin
    check_eq_int(0, int'(wr_log[0].row), "sclr_v4_row", "seg 0 at V4", "o_c_wr_row");
  end
  // Next LAT+2 cycles must produce 0 additional writes (seg 1, 2, 3 and incoming seg 9 all dropped)
  drive_idle_cycles(LAT + 2);
  wr_after = wr_log.size();
  check_eq_int(wr_before, wr_after, "sclr_v1_v3_dropped", "after full soft_clr", "wr_log.size");

  // 5. Back-to-back soft clears
  pulse_soft_clr("sclr_b2b_1");
  pulse_soft_clr("sclr_b2b_2");

  // 6. Async reset mid-flight while pipeline is completely full (4 stages)
  clear_vpu_logs();
  for (int k = 0; k < 4; k++) begin
    for (int c = 0; c < P; c++) seg_data[32*c +: 32] = 32'(2000 * (k + 1) + c);
    drive_segment(5'(k), 5'd0, 8'hFF, seg_data, ic, 1'b0);
  end
  // Async reset while o_c_wr_en == 1: must clear immediately before next posedge!
  apply_reset(3, 1'b1);
  clear_vpu_logs();
  drive_idle_cycles(LAT + 2);
  check_eq_int(0, wr_log.size(), "async_rst_flushed", "post async reset", "wr_log.size");

  // 7. Clean recovery: run a full matrix job in both POST_EN=1 and POST_EN=0 modes
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  run_matrix_job_and_check(4, 8, 4, cfg, 0, 32'h1001_0001, "REC_POST1");

  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b0;
  run_matrix_job_and_check(4, 8, 4, cfg, 0, 32'h1001_0002, "REC_POST0");
endtask
