// =============================================================================
// gemm_rf_perf.sv — bộ đếm hiệu năng của Register File
// Spec : docs/modules/register_file/gemm_register_file_spec.pdf, mục 5 (Bộ đếm hiệu năng)
//
// Mỗi chu kỳ có i_busy = 1 (i_busy là busy_flag, nên chu kỳ chấp nhận tác vụ không được đếm):
//   TOTAL++; LOAD++ nếu i_load; COMPUTE++ nếu i_comp; STORE++ nếu i_store.
// Mỗi bộ đếm bão hòa ở 0xFFFF_FFFF, về 0 khi i_clr (chấp nhận tác vụ hoặc soft clear) và khi reset,
// giữ giá trị sau khi tác vụ kết thúc. Ba pha chồng nhau nên LOAD + COMPUTE + STORE có thể lớn hơn TOTAL.
// =============================================================================
module gemm_rf_perf (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_clr,
  input  logic        i_busy,
  input  logic        i_load,
  input  logic        i_comp,
  input  logic        i_store,
  output logic [31:0] o_total,
  output logic [31:0] o_load,
  output logic [31:0] o_comp,
  output logic [31:0] o_store
);

  localparam logic [31:0] SAT = 32'hFFFF_FFFF;

  logic [31:0] cnt_total, cnt_load, cnt_comp, cnt_store;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt_total <= 32'd0;
      cnt_load  <= 32'd0;
      cnt_comp  <= 32'd0;
      cnt_store <= 32'd0;
    end else if (i_clr) begin
      cnt_total <= 32'd0;
      cnt_load  <= 32'd0;
      cnt_comp  <= 32'd0;
      cnt_store <= 32'd0;
    end else if (i_busy) begin
      if (cnt_total != SAT)           cnt_total <= cnt_total + 32'd1;
      if (i_load  && cnt_load  != SAT) cnt_load  <= cnt_load  + 32'd1;
      if (i_comp  && cnt_comp  != SAT) cnt_comp  <= cnt_comp  + 32'd1;
      if (i_store && cnt_store != SAT) cnt_store <= cnt_store + 32'd1;
    end
  end

  assign o_total = cnt_total;
  assign o_load  = cnt_load;
  assign o_comp  = cnt_comp;
  assign o_store = cnt_store;

endmodule
