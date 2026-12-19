// Vplan TC_VPU_007: All 8 valid prefix masks (8'h01..8'hFF), all 4 columns j0={0,8,16,24},
// all rows 0..31, masked-lane poison isolation, and boundary matrix shapes (D-26).
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [7:0]      masks [0:7];
  int              ic;

  apply_reset(3, 1'b1);
  masks = '{8'h01, 8'h03, 8'h07, 8'h0F, 8'h1F, 8'h3F, 8'h7F, 8'hFF};

  // ---------------------------------------------------------------------------
  // 1. Quét đủ 8 mask hợp lệ x 4 cột j0={0,8,16,24} cho cả POST_EN=1 và POST_EN=0
  //    Lane mask=0 nạp cực trị độc trên cả i_row_data và i_bias_rd_data;
  //    kiểm không ảnh hưởng lane hợp lệ và C SRAM giữ nguyên sentinel ở byte/word ngoài mask!
  // ---------------------------------------------------------------------------
  for (int post = 0; post < 2; post++) begin
    cfg.post_en = 1'(post);
    cfg.relu_en = 1'(post);
    cfg.m0      = 32'd1717986918;
    cfg.sh      = 5'd4;
    set_cfg(cfg);

    for (int mi = 0; mi < 8; mi++) begin
      logic [7:0] m;
      m = masks[mi];
      c_sram_clear(C_SENTINEL);
      clear_vpu_logs();
      bias_clear_all(BIAS_POISON);

      // Chỉ đánh dấu bias hợp lệ cho các lane có mask = 1 ở 4 cột j0
      for (int col_idx = 0; col_idx < 4; col_idx++) begin
        int j0;
        j0 = col_idx * 8;
        for (int c = 0; c < P; c++) begin
          if (m[c]) bias_set(j0 + c, 32'((j0 + c + 1) * 50 * ((c % 2) ? -1 : 1)));
        end
      end

      // Phát 4 cột j0 = 0, 8, 16, 24 vào hàng r = mi*4 + col_idx (phủ đủ 0..31)
      for (int col_idx = 0; col_idx < 4; col_idx++) begin
        int              row_i, j0;
        logic [32*P-1:0] rdata;
        row_i = mi * 4 + col_idx;
        j0    = col_idx * 8;
        for (int c = 0; c < P; c++) begin
          if (m[c])
            rdata[32*c +: 32] = 32'((row_i + 1) * 200 + (j0 + c) * 37);
          else
            // Giá trị độc/cực trị trên lane bị mask
            rdata[32*c +: 32] = (c % 2 == 0) ? 32'h8000_0000 : 32'h7FFF_FFFF;
        end
        drive_segment(5'(row_i), 5'(j0), m, rdata, ic);
      end

      finish_stream(1);
      check_segment_logs(cfg, $sformatf("MASK_P%0d_M%02x", post, m));

      // Kiểm sentinel C SRAM trên các lane mask = 0 của 4 hàng vừa ghi
      for (int col_idx = 0; col_idx < 4; col_idx++) begin
        int row_i, j0;
        row_i = mi * 4 + col_idx;
        j0    = col_idx * 8;
        for (int c = 0; c < P; c++) begin
          if (!m[c]) begin
            int j, waddr;
            j = j0 + c;
            if (post == 0) begin
              waddr = (row_i << 5) | j;
              check_eq32(C_SENTINEL, c_sram[waddr], "mask_sent_i32",
                         $sformatf("m=0x%02x r=%0d j=%0d", m, row_i, j), "c_sram");
            end else begin
              int blane;
              waddr = (row_i << 5) | (j >> 2);
              blane = j & 3;
              check_cond(c_sram[waddr][8*blane +: 8] === C_SENTINEL[8*blane +: 8],
                         "mask_sent_i8", $sformatf("m=0x%02x r=%0d j=%0d", m, row_i, j),
                         $sformatf("byte exp=0x%02x act=0x%02x",
                                   C_SENTINEL[8*blane +: 8], c_sram[waddr][8*blane +: 8]));
            end
          end
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Ma trận biên theo D-26 (M tùy ý 1..32, N bội của 4 trong 4..32)
  // ---------------------------------------------------------------------------
  begin
    int m_arr [0:5];
    int n_arr [0:5];
    m_arr = '{1, 7, 9, 20, 31, 32};
    n_arr = '{4, 12, 20, 12, 28, 32};
    for (int k = 0; k < 6; k++) begin
      cfg.post_en = 1'b1;
      cfg.relu_en = 1'(k % 2);
      cfg.m0      = 32'd1500000000;
      cfg.sh      = 5'(k * 3);
      run_matrix_job_and_check(m_arr[k], n_arr[k], 8, cfg, 0,
                               32'h7007_0000 ^ 32'(k),
                               $sformatf("BOUND_I8_%0dX%0d", m_arr[k], n_arr[k]));
    end
  end
endtask
