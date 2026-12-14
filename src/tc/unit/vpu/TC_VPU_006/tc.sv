// Vplan TC_VPU_006: Full sweep of all 32 shift amounts sh = 0..31 x RELU_EN = {0,1}
// + saturation & ReLU boundaries y in {-130..-127, -2..2, 126..129}.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg0, seg1, seg2;
  int              ic;

  apply_reset(3, 1'b1);
  bias_clear_all(32'd0);
  for (int j = 0; j < 8; j++) bias_set(j, 32'd0);

  // ---------------------------------------------------------------------------
  // 1. Biên kẹp & ReLU chính xác (M0 = 2^30, sh = 0 -> acc = 2*y cho đúng y!)
  // ---------------------------------------------------------------------------
  // seg0: y = {-130, -129, -128, -127, -2, -1, 0, 1}
  seg0[32*0 +: 32] = -32'sd260;
  seg0[32*1 +: 32] = -32'sd258;
  seg0[32*2 +: 32] = -32'sd256;
  seg0[32*3 +: 32] = -32'sd254;
  seg0[32*4 +: 32] = -32'sd4;
  seg0[32*5 +: 32] = -32'sd2;
  seg0[32*6 +: 32] =  32'sd0;
  seg0[32*7 +: 32] =  32'sd2;

  // seg1: y = {2, 64, 125, 126, 127, 128, 129, 500}
  seg1[32*0 +: 32] =  32'sd4;
  seg1[32*1 +: 32] =  32'sd128;
  seg1[32*2 +: 32] =  32'sd250;
  seg1[32*3 +: 32] =  32'sd252;
  seg1[32*4 +: 32] =  32'sd254;
  seg1[32*5 +: 32] =  32'sd256;
  seg1[32*6 +: 32] =  32'sd258;
  seg1[32*7 +: 32] =  32'sd1000;

  for (int r = 0; r < 2; r++) begin
    cfg.post_en = 1'b1;
    cfg.relu_en = 1'(r);
    cfg.m0      = 32'h4000_0000; // 2^30
    cfg.sh      = 5'd0;
    set_cfg(cfg);
    clear_vpu_logs();
    drive_segment(5'd0, 5'd0, 8'hFF, seg0, ic);
    drive_segment(5'd1, 5'd0, 8'hFF, seg1, ic);
    finish_stream(1);
    check_segment_logs(cfg, $sformatf("CLAMP_BOUND_R%0d", r));
  end

  // ---------------------------------------------------------------------------
  // 2. Quét toàn bộ 32 mức dịch sh = 0..31 với cả RELU=0 và RELU=1, dùng nhiều giá trị acc dương/âm/cực trị
  // ---------------------------------------------------------------------------
  seg2[32*0 +: 32] = -32'sd2147483648;
  seg2[32*1 +: 32] =  32'sd2147483647;
  seg2[32*2 +: 32] = -32'sd524288;
  seg2[32*3 +: 32] =  32'sd524288;
  seg2[32*4 +: 32] = -32'sd1000000000;
  seg2[32*5 +: 32] =  32'sd1000000000;
  seg2[32*6 +: 32] = -32'sd12345;
  seg2[32*7 +: 32] =  32'sd12345;

  for (int j = 0; j < 8; j++) begin
    bias_set(j, (j % 2 == 0) ? 32'sd777 : -32'sd999);
  end

  for (int sh = 0; sh < 32; sh++) begin
    for (int r = 0; r < 2; r++) begin
      cfg.post_en = 1'b1;
      cfg.relu_en = 1'(r);
      cfg.m0      = (sh % 2 == 0) ? 32'd1717986918 : -32'd1717986918;
      cfg.sh      = 5'(sh);
      set_cfg(cfg);
      clear_vpu_logs();
      drive_segment(5'(sh), 5'd0, 8'hFF, seg2, ic);
      finish_stream(1);
      check_segment_logs(cfg, $sformatf("SH_SWEEP_%0d_R%0d", sh, r));
    end
  end
endtask
