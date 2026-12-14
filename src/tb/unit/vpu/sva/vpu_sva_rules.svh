// =============================================================================
// sva/vpu_sva_rules.svh — Các luật Concurrent SVA (AS-01..AS-06, BB-01..BB-07) & Cover
// Được `include bên trong module vpu_sva_checker
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Concurrent SVA Properties — Các Assertion bắt buộc từ Spec (AS-01..AS-06)
  // ---------------------------------------------------------------------------

  // AS-01: i_row_valid -> i_row_col[2:0] == 0
  p_as01_row_col_align: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_row_valid |-> (i_row_col[2:0] == 3'b000)
  ) else sva_fail("AS-01", $sformatf("i_row_col[2:0]=%b != 0 when i_row_valid=1", i_row_col[2:0]));

  // AS-02: i_row_valid -> (i_row_mask != 0) && $onehot({1'b0, i_row_mask} + 9'd1)
  p_as02_row_mask_valid: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_row_valid |-> ((i_row_mask != '0) && $onehot({1'b0, i_row_mask} + 9'd1))
  ) else sva_fail("AS-02", $sformatf("invalid i_row_mask=0x%02x", i_row_mask));

  // AS-03: o_bias_rd_en -> i_post_en
  p_as03_bias_rd_post: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_bias_rd_en |-> i_post_en
  ) else sva_fail("AS-03", "o_bias_rd_en asserted while i_post_en=0");

  // AS-04: pipeline đang có phần tử hợp lệ -> cấu hình giữ ổn định
  p_as04_cfg_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (|vld_sr) |-> ($stable(i_post_en) && $stable(i_relu_en) &&
                   $stable(i_quant_m0) && $stable(i_quant_shift))
  ) else sva_fail("AS-04", "config changed while VPU pipeline active");

  // AS-05: o_c_wr_en -> o_c_wr_fmt == i_post_en
  p_as05_wr_fmt: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en |-> (o_c_wr_fmt === i_post_en)
  ) else sva_fail("AS-05", $sformatf("o_c_wr_fmt=%b != i_post_en=%b", o_c_wr_fmt, i_post_en));

  // AS-06: o_c_wr_en <-> i_row_valid trễ đúng LAT = 4 chu kỳ (khi không bị soft_clr)
  p_as06_latency: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en === vld_sr[LAT-1]
  ) else sva_fail("AS-06", $sformatf("o_c_wr_en=%b != exp=%b (LAT=%0d)", o_c_wr_en, vld_sr[LAT-1], LAT));

  // ---------------------------------------------------------------------------
  // 2. Các SVA Black-Box Giao diện Bổ sung (BB-01..BB-07)
  // ---------------------------------------------------------------------------

  // BB-01: o_bias_rd_en === (i_row_valid && i_post_en) hai chiều
  p_bb01_bias_rd_eq: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_bias_rd_en === (i_row_valid && i_post_en)
  ) else sva_fail("BB-01", $sformatf("o_bias_rd_en=%b != (vld=%b && post=%b)",
                                     o_bias_rd_en, i_row_valid, i_post_en));

  // BB-02: o_bias_rd_col === i_row_col và chia hết cho 8 khi đọc bias
  p_bb02_bias_rd_col: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_bias_rd_en |-> ((o_bias_rd_col === i_row_col) && (o_bias_rd_col[2:0] == 3'b000))
  ) else sva_fail("BB-02", $sformatf("o_bias_rd_col=%0d != i_row_col=%0d", o_bias_rd_col, i_row_col));

  // BB-03: Khi o_c_wr_en && o_c_wr_fmt (INT8), 192 bit cao [255:64] phải bằng 0
  p_bb03_int8_upper_zero: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_c_wr_en && o_c_wr_fmt) |-> (o_c_wr_data[32*P-1 : 8*P] === '0)
  ) else sva_fail("BB-03", "o_c_wr_data[255:64] non-zero in INT8 mode");

  // BB-04: Metadata (row, col, mask) trễ đúng LAT = 4 chu kỳ khớp đầu vào
  p_bb04_meta_delay: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en |-> ((o_c_wr_row === row_sr[LAT-1]) &&
                   (o_c_wr_col === col_sr[LAT-1]) &&
                   (o_c_wr_mask === mask_sr[LAT-1]))
  ) else sva_fail("BB-04", $sformatf("meta mismatch exp=(%0d,%0d,0x%02x) act=(%0d,%0d,0x%02x)",
                                     row_sr[LAT-1], col_sr[LAT-1], mask_sr[LAT-1],
                                     o_c_wr_row, o_c_wr_col, o_c_wr_mask));

  // BB-05: Khi o_c_wr_en, o_c_wr_col chia hết cho 8 và o_c_wr_mask hợp lệ khác 0
  p_bb05_wr_meta_valid: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en |-> ((o_c_wr_col[2:0] == 3'b000) &&
                   (o_c_wr_mask != '0) &&
                   $onehot({1'b0, o_c_wr_mask} + 9'd1))
  ) else sva_fail("BB-05", $sformatf("invalid wr meta col=%0d mask=0x%02x", o_c_wr_col, o_c_wr_mask));

  // BB-06: i_soft_clr xóa o_c_wr_en về 0 ở chu kỳ kế
  p_bb06_soft_clr: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr |=> !o_c_wr_en
  ) else sva_fail("BB-06", "o_c_wr_en did not clear on cycle after i_soft_clr");

  // BB-07: Không X/Z trên o_c_wr_en sau reset và trên các trường điều khiển khi o_c_wr_en=1
  p_bb07_no_x_en: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !$isunknown(o_c_wr_en)
  ) else sva_fail("BB-07", "X/Z detected on o_c_wr_en");

  p_bb07_no_x_ctrl: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en |-> !$isunknown({o_c_wr_fmt, o_c_wr_row, o_c_wr_col, o_c_wr_mask})
  ) else sva_fail("BB-07", "X/Z detected on o_c_wr_fmt/row/col/mask when o_c_wr_en=1");

  // ---------------------------------------------------------------------------
  // 3. Native SVA Cover Properties (tương thích Verilator 5.020 + Questa)
  // ---------------------------------------------------------------------------
  c_post_relu:    cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en && o_c_wr_fmt && i_relu_en);
  c_post_norelu:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en && o_c_wr_fmt && !i_relu_en);
  c_bypass:       cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en && !o_c_wr_fmt);
  c_partial_mask: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en && (o_c_wr_mask != 8'hFF));
  c_b2b_wr:       cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_c_wr_en && prev_out_vld);
  c_sclr_active:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr && (|vld_sr));
  c_sclr_on_wr:   cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr && o_c_wr_en);
