// =============================================================================
// gemm_vpu.sv — Vector Post-Processing Unit (VPU)
// Spec : docs/modules/vpu/gemm_vpu_spec.pdf (baseline v1.0)
// Module con: gemm_vpu_lane (u_lane x P), gemm_vpu_requant (u_rq trong lane)
//
// Pipeline thẳng LAT = 3 + MUL_STAGES = 4 chu kỳ (V1..V4), thông lượng 1 đoạn
// hàng/chu kỳ, không có backpressure, không có đầu ra lỗi.
// Đường tổ hợp duy nhất input -> output: o_bias_rd_en, o_bias_rd_col.
// =============================================================================
module gemm_vpu #(
  parameter int P          = 8,
  parameter int MUL_STAGES = 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_soft_clr,
  // ---- Cấu hình job đang tính (FSM)
  input  logic              i_post_en,
  input  logic              i_relu_en,
  input  logic [31:0]       i_quant_m0,
  input  logic [4:0]        i_quant_shift,
  // ---- Luồng hàng vào (array)
  input  logic              i_row_valid,
  input  logic [4:0]        i_row_idx,
  input  logic [4:0]        i_row_col,
  input  logic [32*P-1:0]   i_row_data,
  input  logic [P-1:0]      i_row_mask,
  // ---- Đọc BIAS (SRAM, trễ 1)
  output logic              o_bias_rd_en,
  output logic [4:0]        o_bias_rd_col,
  input  logic [32*P-1:0]   i_bias_rd_data,
  // ---- Ghi C (SRAM)
  output logic              o_c_wr_en,
  output logic              o_c_wr_fmt,
  output logic [4:0]        o_c_wr_row,
  output logic [4:0]        o_c_wr_col,
  output logic [32*P-1:0]   o_c_wr_data,
  output logic [P-1:0]      o_c_wr_mask
);

  localparam int LAT = 3 + MUL_STAGES;

  // ---- Kiểm tra tham số lúc elaboration (spec mục 2, D-04, D-05) ----
  if (P != 8) begin : g_bad_p
    $error("gemm_vpu: P phải bằng 8 (D-04)");
  end
  if (MUL_STAGES != 1) begin : g_bad_mul_stages
    $error("gemm_vpu: MUL_STAGES phải bằng 1 trong baseline (D-05)");
  end
  if (LAT != gemm_pkg::VPU_LATENCY) begin : g_bad_lat
    $error("gemm_vpu: LAT phải bằng gemm_pkg::VPU_LATENCY");
  end

  // ===========================================================================
  // Đọc BIAS — đường tổ hợp duy nhất input -> output (chu kỳ D)
  // ===========================================================================
  assign o_bias_rd_en  = i_row_valid && i_post_en;
  assign o_bias_rd_col = i_row_col;

  // ===========================================================================
  // Chuỗi bit hợp lệ V1..V4 (D-21: reset bất đồng bộ về 0, soft_clr đồng bộ)
  // ===========================================================================
  logic vld1;
  logic vld2;
  logic vld3;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vld1      <= 1'b0;
      vld2      <= 1'b0;
      vld3      <= 1'b0;
      o_c_wr_en <= 1'b0;
    end else if (i_soft_clr) begin
      vld1      <= 1'b0;
      vld2      <= 1'b0;
      vld3      <= 1'b0;
      o_c_wr_en <= 1'b0;
    end else begin
      vld1      <= i_row_valid;
      vld2      <= vld1;
      vld3      <= vld2;
      o_c_wr_en <= vld3;
    end
  end

  // ===========================================================================
  // Đường dữ liệu 8 lane song song (V1..V3 + requant tổ hợp)
  // ===========================================================================
  logic [31:0]     lane_y [0:P-1];
  logic [8*P-1:0]  lane_y_i8;
  logic [32*P-1:0] lane_y_i32;

  for (genvar c = 0; c < P; c++) begin : g_lane
    gemm_vpu_lane u_lane (
      .clk       (clk),
      .i_post_en (i_post_en),
      .i_relu_en (i_relu_en),
      .i_m0      (i_quant_m0),
      .i_sh      (i_quant_shift),
      .i_c       (i_row_data[32*c +: 32]),
      .i_bias    (i_bias_rd_data[32*c +: 32]),
      .o_y       (lane_y[c])
    );

    assign lane_y_i8[8*c +: 8]    = lane_y[c][7:0];
    assign lane_y_i32[32*c +: 32] = lane_y[c];
  end

  // ===========================================================================
  // Metadata V1..V3 & Thanh ghi đầu ra V4 (D-21: dữ liệu thuần, không reset)
  // ===========================================================================
  logic [4:0]   row1, row2, row3;
  logic [4:0]   col1, col2, col3;
  logic [P-1:0] mask1, mask2, mask3;

  always_ff @(posedge clk) begin
    row1  <= i_row_idx;
    col1  <= i_row_col;
    mask1 <= i_row_mask;

    row2  <= row1;
    col2  <= col1;
    mask2 <= mask1;

    row3  <= row2;
    col3  <= col2;
    mask3 <= mask2;

    o_c_wr_fmt  <= i_post_en;
    o_c_wr_row  <= row3;
    o_c_wr_col  <= col3;
    o_c_wr_mask <= mask3;
    o_c_wr_data <= i_post_en ? {{(24*P){1'b0}}, lane_y_i8} : lane_y_i32;
  end

  // ===========================================================================
  // Assertion nội bộ trong RTL (chỉ mô phỏng, spec mục 8: AS-01 .. AS-06)
  // ===========================================================================
`ifdef SIM
  /* verilator lint_off SYNCASYNCNET */
  logic [LAT-1:0] sva_vld_sr;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sva_vld_sr <= '0;
    end else if (i_soft_clr) begin
      sva_vld_sr <= '0;
    end else begin
      sva_vld_sr <= {sva_vld_sr[LAT-2:0], i_row_valid};
    end
  end

  // AS-01: i_row_valid -> i_row_col[2:0] == 0
  p_rtl_as01: assert property (
    @(posedge clk) disable iff (!rst_n)
    i_row_valid |-> (i_row_col[2:0] == 3'b000)
  ) else $error("TEST FAILED: [gemm_vpu AS-01] i_row_col[2:0]=%b != 0 when i_row_valid=1", i_row_col[2:0]);

  // AS-02: i_row_valid -> (i_row_mask != 0) && $onehot({1'b0, i_row_mask} + 9'd1)
  p_rtl_as02: assert property (
    @(posedge clk) disable iff (!rst_n)
    i_row_valid |-> ((i_row_mask != '0) && $onehot({1'b0, i_row_mask} + 9'd1))
  ) else $error("TEST FAILED: [gemm_vpu AS-02] invalid i_row_mask=0x%02x", i_row_mask);

  // AS-03: o_bias_rd_en -> i_post_en
  p_rtl_as03: assert property (
    @(posedge clk) disable iff (!rst_n)
    o_bias_rd_en |-> i_post_en
  ) else $error("TEST FAILED: [gemm_vpu AS-03] o_bias_rd_en=1 when i_post_en=0");

  // AS-04: (vld1 || vld2 || vld3 || o_c_wr_en) -> $stable của 4 tín hiệu cấu hình
  p_rtl_as04: assert property (
    @(posedge clk) disable iff (!rst_n)
    (vld1 || vld2 || vld3 || o_c_wr_en) |->
      ($stable(i_post_en) && $stable(i_relu_en) &&
       $stable(i_quant_m0) && $stable(i_quant_shift))
  ) else $error("TEST FAILED: [gemm_vpu AS-04] config changed while VPU pipeline active");

  // AS-05: o_c_wr_en -> o_c_wr_fmt == i_post_en
  p_rtl_as05: assert property (
    @(posedge clk) disable iff (!rst_n)
    o_c_wr_en |-> (o_c_wr_fmt == i_post_en)
  ) else $error("TEST FAILED: [gemm_vpu AS-05] o_c_wr_fmt=%b != i_post_en=%b", o_c_wr_fmt, i_post_en);

  // AS-06: o_c_wr_en <-> i_row_valid trễ đúng LAT = 4 chu kỳ (khi không bị i_soft_clr)
  p_rtl_as06: assert property (
    @(posedge clk) disable iff (!rst_n)
    o_c_wr_en === sva_vld_sr[LAT-1]
  ) else $error("TEST FAILED: [gemm_vpu AS-06] o_c_wr_en=%b != delayed valid=%b", o_c_wr_en, sva_vld_sr[LAT-1]);
  /* verilator lint_on SYNCASYNCNET */
`endif

endmodule
