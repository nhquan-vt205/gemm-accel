// Vplan TC_VPU_004: D-27 arithmetic extremes:
//   - A1: acc = -2^31, M0 = -2^31 (34/33-bit mandatory width bug test: prod=+2^62, sh=0 -> Y=+127!)
//   - A2: 32-bit wrap mod 2^32 on C + bias (NO saturation on acc)
//   - A6: Negative M0 sign flips, M0 = 0, +1, -1, 2^30, 2^31-1, -2^31
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] seg_data;
  int              ic;
  logic [31:0]     m0_list [0:6];

  apply_reset(3, 1'b1);

  // ---------------------------------------------------------------------------
  // 1. Trường hợp D-27 kinh điển: acc = -2^31, M0 = -2^31 trên mọi sh = 0..31 và relu = 0,1
  // ---------------------------------------------------------------------------
  bias_clear_all(32'd0);
  // Tạo acc = -2^31 theo nhiều tổ hợp C + bias (kể cả wrap!)
  bias_set(0, 32'h0000_0000); // c = -2^31, bias = 0       -> acc = -2^31
  bias_set(1, 32'h0000_0001); // c = 2^31-1, bias = +1     -> acc = -2^31 (WRAP dương!)
  bias_set(2, 32'h7FFF_FFFF); // c = +1, bias = 2^31-1     -> acc = -2^31 (WRAP dương!)
  bias_set(3, 32'hFFFF_FFFF); // c = -2^31, bias = -1      -> acc = 2^31-1 (WRAP âm!)
  bias_set(4, 32'h8000_0000); // c = -2^31, bias = -2^31   -> acc = 0 (WRAP!)
  bias_set(5, 32'h0000_0001); // c = -1, bias = +1         -> acc = 0
  bias_set(6, 32'h8000_0000); // c = +1, bias = -2^31      -> acc = -2^31 + 1
  bias_set(7, 32'h7FFF_FFFF); // c = 2^31-1, bias = 2^31-1 -> acc = -2 (WRAP!)

  seg_data[32*0 +: 32] = 32'h8000_0000;
  seg_data[32*1 +: 32] = 32'h7FFF_FFFF;
  seg_data[32*2 +: 32] = 32'h0000_0001;
  seg_data[32*3 +: 32] = 32'h8000_0000;
  seg_data[32*4 +: 32] = 32'h8000_0000;
  seg_data[32*5 +: 32] = 32'hFFFF_FFFF;
  seg_data[32*6 +: 32] = 32'h0000_0001;
  seg_data[32*7 +: 32] = 32'h7FFF_FFFF;

  m0_list = '{32'h8000_0000, 32'h7FFF_FFFF, 32'h4000_0000,
              32'hFFFF_FFFF, 32'h0000_0001, 32'h0000_0000, 32'hC000_0000};

  for (int mi = 0; mi < 7; mi++) begin
    for (int r = 0; r < 2; r++) begin
      int sh_samples [0:5];
      sh_samples = '{0, 1, 15, 29, 30, 31};
      for (int si = 0; si < 6; si++) begin
        cfg.post_en = 1'b1;
        cfg.relu_en = 1'(r);
        cfg.m0      = m0_list[mi];
        cfg.sh      = 5'(sh_samples[si]);
        set_cfg(cfg);
        clear_vpu_logs();
        drive_segment(5'(si), 5'd0, 8'hFF, seg_data, ic);
        finish_stream(1);
        check_segment_logs(cfg, $sformatf("D27_M%0d_R%0d_S%0d", mi, r, sh_samples[si]));

        // Khẳng định tường minh lỗi 32-bit kinh điển tại acc = M0 = -2^31, sh = 0: lane 0,1,2 PHẢI bằng +127!
        if (m0_list[mi] == 32'h8000_0000 && sh_samples[si] == 0) begin
          for (int c = 0; c <= 2; c++) begin
            logic signed [7:0] act_y;
            act_y = $signed(wr_log[0].data[8*c +: 8]);
            check_cond(act_y == 8'sd127, "d27_34bit_guard",
                       $sformatf("lane=%0d relu=%0d acc=-2^31 M0=-2^31 sh=0", c, r),
                       $sformatf("Y exp=127 act=%0d", act_y));
          end
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Quét acc = -2^31, M0 = -2^31 trên toàn bộ sh = 0..31 (kiểm bậc chuyển dịch từ +127 về +1)
  // ---------------------------------------------------------------------------
  for (int sh = 0; sh < 32; sh++) begin
    cfg.post_en = 1'b1;
    cfg.relu_en = 1'b0;
    cfg.m0      = 32'h8000_0000;
    cfg.sh      = 5'(sh);
    set_cfg(cfg);
    clear_vpu_logs();
    drive_segment(5'(sh), 5'd0, 8'hFF, seg_data, ic);
    finish_stream(1);
    check_segment_logs(cfg, $sformatf("D27_FULLSH_%0d", sh));
  end
endtask
