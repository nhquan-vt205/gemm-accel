// =============================================================================
// gemm_register_file.sv — Register File: đầu mối MMIO duy nhất giữa CPU và accelerator
// Spec : docs/modules/register_file/gemm_register_file_spec.pdf
//
// Gồm ba khối con:
//   gemm_axil_slave : giao thức AXI4-Lite (bắt tay valid/ready, chốt dữ liệu ghi/đọc)
//   gemm_rf_regs    : giải mã thanh ghi, DESC_PTR, STATUS, START/SOFT_RESET, mux đọc
//   gemm_rf_perf    : bốn bộ đếm hiệu năng
// Port list khớp spec và đã được nối trong gemm_accel_top; muốn đổi port thì sửa spec trong cùng PR.
// Assertion AS-01 .. AS-10 của spec nằm trong `ifdef SIM của module chứa tín hiệu liên quan
// (slave: AS-01/02/07; regs: AS-03..06, AS-08/09; file này: AS-10).
// =============================================================================
module gemm_register_file #(
  parameter int P = 8   // chỉ nhận 8 (D-04); ghi vào HW_CONFIG[7:0]
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_soft_clr,
  // ---- AXI4-Lite slave (17 port, bảng 6-2 spec hệ thống)
  input  logic [31:0]       s_axi_awaddr,
  input  logic              s_axi_awvalid,
  output logic              s_axi_awready,
  input  logic [31:0]       s_axi_wdata,
  input  logic [3:0]        s_axi_wstrb,
  input  logic              s_axi_wvalid,
  output logic              s_axi_wready,
  output logic [1:0]        s_axi_bresp,
  output logic              s_axi_bvalid,
  input  logic              s_axi_bready,
  input  logic [31:0]       s_axi_araddr,
  input  logic              s_axi_arvalid,
  output logic              s_axi_arready,
  output logic [31:0]       s_axi_rdata,
  output logic [1:0]        s_axi_rresp,
  output logic              s_axi_rvalid,
  input  logic              s_axi_rready,
  // ---- Register File -> FSM
  output logic              o_start_pulse,
  output logic              o_soft_req,
  output logic [31:0]       o_cfg_desc_ptr,
  // ---- FSM -> Register File
  input  logic              i_soft_busy,
  input  logic              i_done_pulse,
  input  logic              i_err_pulse,
  input  logic [3:0]        i_err_code,
  input  logic              i_perf_load,
  input  logic              i_perf_comp,
  input  logic              i_perf_store,
  input  logic [31:0]       i_err_desc_addr,
  input  logic [31:0]       i_desc_done_cnt
);

  // ---- gemm_axil_slave <-> gemm_rf_regs
  logic        wr_fire;
  logic [9:0]  wr_addr;
  logic [31:0] wr_data;
  logic [3:0]  wr_strb;
  logic [9:0]  rd_addr;
  logic [31:0] rd_data;
  // ---- gemm_rf_regs <-> gemm_rf_perf
  logic        busy_flag;
  logic        perf_clr;
  logic [31:0] perf_total, perf_load, perf_comp, perf_store;

  gemm_axil_slave u_axil (
    .clk, .rst_n,
    .s_axi_awaddr, .s_axi_awvalid, .s_axi_awready,
    .s_axi_wdata, .s_axi_wstrb, .s_axi_wvalid, .s_axi_wready,
    .s_axi_bresp, .s_axi_bvalid, .s_axi_bready,
    .s_axi_araddr, .s_axi_arvalid, .s_axi_arready,
    .s_axi_rdata, .s_axi_rresp, .s_axi_rvalid, .s_axi_rready,
    .wr_fire, .wr_addr, .wr_data, .wr_strb, .rd_addr, .rd_data
  );

  gemm_rf_regs #(.P(P)) u_regs (
    .clk, .rst_n, .i_soft_clr,
    .wr_fire, .wr_addr, .wr_data, .wr_strb, .rd_addr, .rd_data,
    .o_start_pulse, .o_soft_req, .o_cfg_desc_ptr,
    .i_soft_busy, .i_done_pulse, .i_err_pulse, .i_err_code,
    .i_err_desc_addr, .i_desc_done_cnt,
    .o_busy(busy_flag), .o_perf_clr(perf_clr),
    .i_perf_total(perf_total), .i_perf_load(perf_load),
    .i_perf_comp(perf_comp), .i_perf_store(perf_store)
  );

  gemm_rf_perf u_perf (
    .clk, .rst_n,
    .i_clr(perf_clr), .i_busy(busy_flag),
    .i_load(i_perf_load), .i_comp(i_perf_comp), .i_store(i_perf_store),
    .o_total(perf_total), .o_load(perf_load), .o_comp(perf_comp), .o_store(perf_store)
  );

`ifdef SIM
  // ---------------------------------------------------------------------------
  // AS-10: đọc offset dự trữ (0x08 … 0x24, 0x3C, mọi offset không liệt kê) trả rdata = 0.
  // CTRL cũng đọc 0 nên được gộp vào. rdata được chốt ở cạnh bắt tay AR, thấy được ở chu kỳ sau.
  // (AS-01, AS-02, AS-07 ở gemm_axil_slave; AS-03 .. AS-06, AS-08, AS-09 ở gemm_rf_regs.)
  // ---------------------------------------------------------------------------
  /* verilator lint_off SYNCASYNCNET */
  logic rd_reads_zero;
  always_comb begin
    case ({rd_addr, 2'b00})
      gemm_pkg::REG_STATUS, gemm_pkg::REG_HW_CONFIG,
      gemm_pkg::REG_PERF_TOTAL, gemm_pkg::REG_PERF_LOAD, gemm_pkg::REG_PERF_COMPUTE, gemm_pkg::REG_PERF_STORE,
      gemm_pkg::REG_DESC_PTR, gemm_pkg::REG_ERR_DESC_ADDR, gemm_pkg::REG_DESC_DONE_CNT:
               rd_reads_zero = 1'b0;
      default: rd_reads_zero = 1'b1;
    endcase
  end

  p_as10: assert property (
    @(posedge clk) disable iff (!rst_n)
    (s_axi_arvalid && s_axi_arready && rd_reads_zero) |=> (s_axi_rdata == 32'd0)
  ) else $error("TEST FAILED: [gemm_register_file AS-10] reserved/CTRL read returned 0x%08h", s_axi_rdata);
  /* verilator lint_on SYNCASYNCNET */
`endif

endmodule
