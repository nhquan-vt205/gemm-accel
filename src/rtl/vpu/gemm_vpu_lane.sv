// =============================================================================
// gemm_vpu_lane.sv — Đường dữ liệu 1 lane của VPU (V1: c1, V2: acc2, V3: prod3)
// Spec : docs/modules/vpu/gemm_vpu_spec.pdf (mục 5.1, bảng 5-1, D-05, D-21, D-27)
//
// Thanh ghi dữ liệu thuần (c1, acc2, prod3): cập nhật mọi chu kỳ, không có reset
// và không có enable (D-21). Độ trễ bên trong lane là 3 tầng thanh ghi; đầu ra
// o_y là tổ hợp từ prod3 (được chốt ở tầng V4 trong gemm_vpu).
// =============================================================================
module gemm_vpu_lane (
  input  logic        clk,
  input  logic        i_post_en,
  input  logic        i_relu_en,
  input  logic [31:0] i_m0,
  input  logic [4:0]  i_sh,
  input  logic [31:0] i_c,
  input  logic [31:0] i_bias,
  output logic [31:0] o_y
);

  logic signed [31:0] c1;
  logic signed [31:0] acc2;
  logic signed [63:0] prod3;

  logic signed [63:0] acc2_ext;
  logic signed [63:0] m0_ext;
  logic signed [63:0] mul_res;
  logic signed [7:0]  y8;

  assign acc2_ext = $signed({{32{acc2[31]}}, acc2});
  assign m0_ext   = $signed({{32{i_m0[31]}}, i_m0});
  assign mul_res  = acc2_ext * m0_ext;

  // ---- Thanh ghi dữ liệu V1 -> V2 -> V3 (D-21: không có reset) ----
  always_ff @(posedge clk) begin
    c1    <= $signed(i_c);
    // Chọn trực tiếp c1 khi i_post_en = 0 để X trên i_bias không lan vào acc2
    acc2  <= i_post_en ? (c1 + $signed(i_bias)) : c1;
    // Nhân có dấu 32x32 -> 64 khi i_post_en = 1; đi thẳng mở rộng dấu khi = 0
    prod3 <= i_post_en ? mul_res : acc2_ext;
  end

  gemm_vpu_requant u_rq (
    .i_prod (prod3),
    .i_sh   (i_sh),
    .i_relu (i_relu_en),
    .o_y    (y8)
  );

  // Mở rộng dấu INT8 lên 32 bit khi i_post_en = 1; giữ nguyên INT32 khi = 0
  assign o_y = i_post_en ? {{24{y8[7]}}, y8} : prod3[31:0];

endmodule
