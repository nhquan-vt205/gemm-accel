// Vplan TC_VPU_002: Spec Section 6.1 numerical example (Table 6-3, M=2, N=8, K=4)
// for both POST_EN=1 and POST_EN=0 + exact Fig 6-1 timing + combinational bias read
// vs registered o_c_wr_* verification.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [32*P-1:0] r0_data, r1_data;
  int              ic0, ic1;
  logic [31:0]     bias_ex [0:7];
  logic signed [31:0] c_row0 [0:7];
  logic signed [31:0] c_row1 [0:7];

  apply_reset(3, 1'b1);

  // Bảng 6-3 spec VPU:
  // bias = (500, -300, 200, -1000, 100, 3000, -50, 25)
  bias_ex = '{32'sd500, -32'sd300, 32'sd200, -32'sd1000,
              32'sd100,  32'sd3000, -32'sd50,  32'sd25};
  // Hàng 0: (-58, 219, 250, 7, 1000, -2000, -1, 0)
  c_row0  = '{-32'sd58, 32'sd219, 32'sd250, 32'sd7,
              32'sd1000, -32'sd2000, -32'sd1, 32'sd0};
  // Hàng 1: (92, 93, -173, -14, -500, 64, 3, -3)
  c_row1  = '{32'sd92, 32'sd93, -32'sd173, -32'sd14,
              -32'sd500, 32'sd64, 32'sd3, -32'sd3};

  for (int c = 0; c < P; c++) begin
    r0_data[32*c +: 32] = c_row0[c];
    r1_data[32*c +: 32] = c_row1[c];
  end

  // ---------------------------------------------------------------------------
  // 1. Kiểm tra đường tổ hợp o_bias_rd_en/col vs thanh ghi o_c_wr_* (C2)
  // ---------------------------------------------------------------------------
  cfg.post_en = 1'b1;
  cfg.relu_en = 1'b1;
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  set_cfg(cfg);
  bias_clear_all(BIAS_POISON);
  for (int j = 0; j < 8; j++) bias_set(j, bias_ex[j]);
  c_sram_clear(C_SENTINEL);
  clear_vpu_logs();

  // Đổi input giữa chu kỳ (trước posedge): o_bias_rd_* phải đổi ngay tổ hợp, o_c_wr_en giữ nguyên 0
  @(negedge clk);
  #1;
  i_row_valid = 1'b1;
  i_row_idx   = 5'd0;
  i_row_col   = 5'd0;
  i_row_mask  = 8'hFF;
  i_row_data  = r0_data;
  #1;
  check_cond(o_bias_rd_en === 1'b1 && o_bias_rd_col === 5'd0, "comb_bias_rd", "pre-posedge D=0",
             $sformatf("o_bias_rd_en=%b col=%0d", o_bias_rd_en, o_bias_rd_col));
  check_cond(o_c_wr_en === 1'b0, "reg_wr_en_unchanged", "pre-posedge D=0",
             $sformatf("o_c_wr_en=%b", o_c_wr_en));

  // Cho cạnh lên D (row 0)
  @(posedge clk);
  ic0 = cyc;
  begin
    vpu_in_rec_t rec;
    rec.row = 5'd0; rec.col = 5'd0; rec.mask = 8'hFF; rec.data = r0_data; rec.cycle = ic0;
    in_log.push_back(rec);
  end

  // Đoạn liên tiếp D+1 (row 1) — khớp Hình 6-1
  drive_segment(5'd1, 5'd0, 8'hFF, r1_data, ic1);
  check_eq_int(ic0 + 1, ic1, "fig6_1_b2b_in", "row0->row1", "ic1");

  finish_stream(2);

  // Kiểm đối chiếu từng word cứng theo Spec mục 6.1 (dòng 451):
  // Hàng 0: word {0,0} = 0x000B000B, word {0,1} = 0x0100191B
  // Hàng 1: word {1,0} = 0x0001000F, word {1,1} = 0x01004D00
  check_segment_logs(cfg, "SPEC_EX_POST1");
  check_eq32(32'h000B_000B, c_sram[(0 << 5) | 0], "spec_ex_i8", "row0 word0", "c_sram[0,0]");
  check_eq32(32'h0100_191B, c_sram[(0 << 5) | 1], "spec_ex_i8", "row0 word1", "c_sram[0,1]");
  check_eq32(32'h0001_000F, c_sram[(1 << 5) | 0], "spec_ex_i8", "row1 word0", "c_sram[1,0]");
  check_eq32(32'h0100_4D00, c_sram[(1 << 5) | 1], "spec_ex_i8", "row1 word1", "c_sram[1,1]");

  // Kiểm chính xác chu kỳ xuất hiện trong Hình 6-1 (D+4 và D+5)
  check_eq_int(ic0 + 4, wr_log[0].cycle, "fig6_1_wr0_cyc", "row0", "wr_log[0].cycle");
  check_eq_int(ic1 + 4, wr_log[1].cycle, "fig6_1_wr1_cyc", "row1", "wr_log[1].cycle");
  check_eq_int(ic0,     bias_rd_log[0].cycle, "fig6_1_brd0_cyc", "row0", "bias_rd_log[0].cycle");
  check_eq_int(ic1,     bias_rd_log[1].cycle, "fig6_1_brd1_cyc", "row1", "bias_rd_log[1].cycle");

  // ---------------------------------------------------------------------------
  // 2. Cùng ví dụ với POST_EN = 0: ghi nguyên 8 word INT32 mỗi hàng, không đọc BIAS
  // ---------------------------------------------------------------------------
  cfg.post_en = 1'b0;
  cfg.relu_en = 1'b1; // Bị bỏ qua khi POST_EN = 0
  cfg.m0      = 32'd1717986918;
  cfg.sh      = 5'd5;
  set_cfg(cfg);
  c_sram_clear(C_SENTINEL);
  clear_vpu_logs();

  drive_segment(5'd0, 5'd0, 8'hFF, r0_data, ic0);
  drive_segment(5'd1, 5'd0, 8'hFF, r1_data, ic1);
  finish_stream(2);

  check_segment_logs(cfg, "SPEC_EX_POST0");
  check_eq_int(0, bias_rd_log.size(), "spec_ex_p0_nobias", "POST_EN=0", "bias_rd_log.size");
  for (int c = 0; c < P; c++) begin
    check_eq32(c_row0[c], c_sram[(0 << 5) | c], "spec_ex_i32_r0", $sformatf("j=%0d", c), "c_sram");
    check_eq32(c_row1[c], c_sram[(1 << 5) | c], "spec_ex_i32_r1", $sformatf("j=%0d", c), "c_sram");
  end
endtask
