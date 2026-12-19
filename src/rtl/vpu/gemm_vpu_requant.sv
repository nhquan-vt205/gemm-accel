// =============================================================================
// gemm_vpu_requant.sv — Khối lượng tử hóa tổ hợp 64-bit -> INT8 cho 1 lane VPU
// Spec : docs/modules/vpu/gemm_vpu_spec.pdf (mục 5.2, bảng 5-3, D-27)
//
// Công thức chuẩn (tương đương hai bước):
//   t = i_prod >>> (30 + i_sh)      (34 bit có dấu, bằng i_prod[63:30] >>> i_sh)
//   y = (t + 1) >>> 1               (làm tròn nửa lên về +inf; giữ đủ 34 bit)
//   lo = i_relu ? 0 : -128
//   o_y = clamp(y, lo, 127)         (INT8 có dấu; chỗ duy nhất có saturation)
// =============================================================================
module gemm_vpu_requant (
  input  logic signed [63:0] i_prod,
  input  logic [4:0]         i_sh,
  input  logic               i_relu,
  output logic signed [7:0]  o_y
);

  // Bộ dịch 34-bit theo i_sh (0..31), tương đương i_prod >>> (30 + i_sh)
  // Không cần bộ dịch 64-bit đầy đủ; chỉ lấy cửa sổ [63:30] mở rộng dấu
  logic signed [33:0] hi34;
  logic signed [33:0] t;
  logic signed [34:0] t_plus_1;
  logic signed [33:0] y;
  logic signed [33:0] lo;

  assign hi34     = $signed(i_prod[63:30]);
  assign t        = hi34 >>> i_sh;
  assign t_plus_1 = $signed({t[33], t}) + 35'sd1;
  assign y        = $signed(t_plus_1[34:1]);
  assign lo       = i_relu ? 34'sd0 : -34'sd128;

  always_comb begin
    if (y > 34'sd127) begin
      o_y = 8'sd127;
    end else if (y < lo) begin
      o_y = i_relu ? 8'sd0 : -8'sd128;
    end else begin
      o_y = $signed(y[7:0]);
    end
  end

  // Các bit thấp [29:0] của i_prod và bit 0 của t_plus_1 không ảnh hưởng sau dịch
  logic _unused_ok;
  assign _unused_ok = &{1'b0, i_prod[29:0], t_plus_1[0], 1'b0};

endmodule
