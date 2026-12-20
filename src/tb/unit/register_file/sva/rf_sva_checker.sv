// =============================================================================
// sva/rf_sva_checker.sv — Module Black-box SVA & Coverage cho gemm_register_file
//
// Chỉ nối vào port của DUT (không nhìn tín hiệu nội bộ). Tổ chức bên trong thư mục sva/:
//   - rf_sva_trackers.svh : busy_flag và địa chỉ đọc đang chờ tái tạo từ port, bộ đếm coverage
//   - rf_sva_rules.svh    : Concurrent assertions (AS-01..AS-10 phần quan sát được từ port, BB-01..BB-06)
// =============================================================================
/* verilator tracing_off */
module rf_sva_checker (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        chk_en,

  input  logic        s_axi_awvalid,
  input  logic        s_axi_awready,
  input  logic        s_axi_wvalid,
  input  logic        s_axi_wready,
  input  logic [1:0]  s_axi_bresp,
  input  logic        s_axi_bvalid,
  input  logic        s_axi_bready,
  input  logic [31:0] s_axi_araddr,
  input  logic        s_axi_arvalid,
  input  logic        s_axi_arready,
  input  logic [31:0] s_axi_rdata,
  input  logic [1:0]  s_axi_rresp,
  input  logic        s_axi_rvalid,
  input  logic        s_axi_rready,

  input  logic        o_start_pulse,
  input  logic        o_soft_req,
  input  logic [31:0] o_cfg_desc_ptr,

  input  logic        i_soft_clr,
  input  logic        i_soft_busy,
  input  logic        i_done_pulse,
  input  logic        i_err_pulse
);
  timeunit 1ns;
  timeprecision 1ps;

  `include "sva/rf_sva_trackers.svh"
  `include "sva/rf_sva_rules.svh"

endmodule
/* verilator tracing_on */
