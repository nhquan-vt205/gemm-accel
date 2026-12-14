// Vplan TC_VPU_005: Half-up rounding (toward +infinity, NOT away-from-zero, NOT round-to-even).
// Tests exact half-way points prod = (2q + 1) * 2^(30 + sh) and adjacent prod +/- 1
// for both positive and negative values, including -0.5 -> 0, +0.5 -> +1, -1.5 -> -1,
// +126.5 -> +127, -127.5 -> -127, -128.5 -> -128, -129.5 -> -128 (clamp).
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic;
  int              q_list [0:15];

  apply_reset(3, 1'b1);
  bias_clear_all(32'd0);
  for (int j = 0; j < 8; j++) bias_set(j, 32'd0);

  // Tập giá trị q phủ dương, âm, 0 và biên INT8 [-130..+129]
  q_list = '{-130, -129, -128, -127, -3, -2, -1, 0,
             1, 2, 3, 63, 125, 126, 127, 128};

  // ---------------------------------------------------------------------------
  // 1. Với M0 = 2^30 (32'h4000_0000), sh = 0:
  //    prod = acc * 2^30.
  //    Với acc = 2q + 1 (lẻ): prod = (2q+1) * 2^30 = (q + 0.5) * 2^31 -> nửa lên = q + 1!
  //    Với acc = 2q     (chẵn): prod = q * 2^31                       -> đúng bằng q!
  // ---------------------------------------------------------------------------
  for (int r = 0; r < 2; r++) begin
    cfg.post_en = 1'b1;
    cfg.relu_en = 1'(r);
    cfg.m0      = 32'h4000_0000; // 2^30
    cfg.sh      = 5'd0;
    set_cfg(cfg);
    clear_vpu_logs();

    for (int g = 0; g < 16; g += 8) begin
      // Nửa chính xác: acc = 2q + 1
      for (int c = 0; c < P; c++) begin
        seg_data[32*c +: 32] = 32'(2 * q_list[g + c] + 1);
      end
      drive_segment(5'(g / 8), 5'd0, 8'hFF, seg_data, ic);

      // Số nguyên chính xác: acc = 2q
      for (int c = 0; c < P; c++) begin
        seg_data[32*c +: 32] = 32'(2 * q_list[g + c]);
      end
      drive_segment(5'(2 + g / 8), 5'd0, 8'hFF, seg_data, ic);
    end

    finish_stream(2);
    check_segment_logs(cfg, $sformatf("HALF_SH0_R%0d", r));

    // Kiểm tra tường minh các điểm nhạy cảm khi RELU=0:
    // seg 0 (g=0): q = {-130,-129,-128,-127,-3,-2,-1,0}, acc = 2q+1 -> exp = clamp(q+1):
    //   q=-129 (-128.5) -> -128; q=-128 (-127.5) -> -127; q=-2 (-1.5) -> -1; q=-1 (-0.5) -> 0; q=0 (+0.5) -> +1
    if (r == 0) begin
      check_eq_int(-128, int'($signed(wr_log[0].data[8*1 +: 8])), "half_neg128p5", "q=-129 (-128.5)", "Y");
      check_eq_int(-127, int'($signed(wr_log[0].data[8*2 +: 8])), "half_neg127p5", "q=-128 (-127.5)", "Y");
      check_eq_int(  -1, int'($signed(wr_log[0].data[8*5 +: 8])), "half_neg1p5",   "q=-2 (-1.5)",     "Y");
      check_eq_int(   0, int'($signed(wr_log[0].data[8*6 +: 8])), "half_neg0p5",   "q=-1 (-0.5)",     "Y");
      check_eq_int(   1, int'($signed(wr_log[0].data[8*7 +: 8])), "half_pos0p5",   "q=0 (+0.5)",      "Y");
      // seg 2 (g=8): q = {1,2,3,63,125,126,127,128}
      check_eq_int( 127, int'($signed(wr_log[2].data[8*5 +: 8])), "half_pos126p5", "q=126 (+126.5)",  "Y");
      check_eq_int( 127, int'($signed(wr_log[2].data[8*6 +: 8])), "half_pos127p5", "q=127 (+127.5)",  "Y");
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Kiểm ngưỡng prod - 1 vs prod vs prod + 1 quanh đúng nửa (cho sh = 0, 1, 5, 16, 30)
  //    Với M0 = 2^30 - 1 (ngay dưới nửa khi acc=1), 2^30 (đúng nửa), 2^30 + 1 (ngay trên nửa):
  //    - acc = +1: prod = 2^30 - 1 (< 0.5 -> 0), 2^30 (= 0.5 -> 1), 2^30 + 1 (> 0.5 -> 1)
  //    - acc = -1: prod = -(2^30 - 1) (> -0.5 -> 0), -2^30 (= -0.5 -> 0), -(2^30 + 1) (< -0.5 -> -1!)
  // ---------------------------------------------------------------------------
  begin
    logic [31:0] m0_eps [0:2];
    m0_eps = '{32'h3FFF_FFFF, 32'h4000_0000, 32'h4000_0001};
    seg_data[32*0 +: 32] =  32'sd1;
    seg_data[32*1 +: 32] = -32'sd1;
    seg_data[32*2 +: 32] =  32'sd3;
    seg_data[32*3 +: 32] = -32'sd3;
    seg_data[32*4 +: 32] =  32'sd253;
    seg_data[32*5 +: 32] = -32'sd255;
    seg_data[32*6 +: 32] =  32'sd255;
    seg_data[32*7 +: 32] = -32'sd257;

    for (int mi = 0; mi < 3; mi++) begin
      cfg.post_en = 1'b1;
      cfg.relu_en = 1'b0;
      cfg.m0      = m0_eps[mi];
      cfg.sh      = 5'd0;
      set_cfg(cfg);
      clear_vpu_logs();
      drive_segment(5'(mi), 5'd0, 8'hFF, seg_data, ic);
      finish_stream(1);
      check_segment_logs(cfg, $sformatf("EPS_HALF_M%0d", mi));
    end
  end

  // ---------------------------------------------------------------------------
  // 3. Điểm đúng nửa tại sh > 0 (sh = 1, 5, 10, 20, 30, 31) với M0 = 2^30:
  //    acc = (2q + 1) << sh -> prod = (2q + 1) * 2^(30 + sh)
  //    và acc +/- 1 để kiểm bit thấp của bộ dịch!
  // ---------------------------------------------------------------------------
  begin
    int sh_arr [0:5];
    sh_arr = '{1, 5, 10, 20, 29, 30};
    for (int si = 0; si < 6; si++) begin
      int sh;
      logic signed [31:0] half_pos, half_neg;
      sh       = sh_arr[si];
      half_pos =  32'sd1 <<< sh;
      half_neg = -(32'sd1 <<< sh);

      seg_data[32*0 +: 32] = half_pos - 32'sd1; // < +0.5 -> 0
      seg_data[32*1 +: 32] = half_pos;          // = +0.5 -> +1
      seg_data[32*2 +: 32] = half_pos + 32'sd1; // > +0.5 -> +1
      seg_data[32*3 +: 32] = half_neg - 32'sd1; // < -0.5 -> -1
      seg_data[32*4 +: 32] = half_neg;          // = -0.5 -> 0
      seg_data[32*5 +: 32] = half_neg + 32'sd1; // > -0.5 -> 0
      seg_data[32*6 +: 32] = (sh < 30) ? (32'sd3 <<< sh) : half_pos;
      seg_data[32*7 +: 32] = (sh < 30) ? (-(32'sd3 <<< sh)) : half_neg;

      cfg.post_en = 1'b1;
      cfg.relu_en = 1'b0;
      cfg.m0      = 32'h4000_0000;
      cfg.sh      = 5'(sh);
      set_cfg(cfg);
      clear_vpu_logs();
      drive_segment(5'(si), 5'd0, 8'hFF, seg_data, ic);
      finish_stream(1);
      check_segment_logs(cfg, $sformatf("HALF_SH%0d", sh));
    end
  end
endtask
