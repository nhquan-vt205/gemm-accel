// =============================================================================
// sva/dma_sva_checker.sv — Module Black-box SVA & Coverage cho gemm_dma_engine
//
// Tổ chức bên trong thư mục sva/:
//   - dma_sva_trackers.svh : Thanh ghi phụ theo dõi giao thức & bộ đếm coverage
//   - dma_sva_rules.svh    : Các luật assert property (AS-01..AS-11, BB-01..BB-08)
// =============================================================================
/* verilator tracing_off */
module dma_sva_checker #(
  parameter int MAX_BURST_BEATS = 16,
  parameter int WFIFO_DEPTH     = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        chk_en,
  input  logic        i_soft_clr,

  // Kênh lệnh đọc
  input  logic        i_rd_start,
  input  logic [1:0]  i_rd_dst,
  input  logic [31:0] i_rd_base,
  input  logic [5:0]  i_rd_rows,
  input  logic [5:0]  i_rd_rwords,
  input  logic [15:0] i_rd_stride,
  input  logic        i_rd_bank,
  input  logic        i_rd_abort,
  input  logic        o_rd_busy,
  input  logic        o_rd_done,
  input  logic        o_rd_error,
  input  logic        o_desc_valid,
  input  logic [3:0]  o_desc_idx,
  input  logic [31:0] o_desc_data,

  // Kênh lệnh ghi
  input  logic        i_wr_start,
  input  logic        i_wr_fmt,
  input  logic [31:0] i_wr_base,
  input  logic [5:0]  i_wr_rows,
  input  logic [5:0]  i_wr_rwords,
  input  logic [15:0] i_wr_stride,
  input  logic        i_wr_bank,
  input  logic        i_wr_abort,
  input  logic        o_wr_busy,
  input  logic        o_wr_done,
  input  logic        o_wr_error,

  // Cổng ghi scratchpad (A, B, BIAS)
  input  logic        o_spm_wr_valid,
  input  logic [1:0]  o_spm_wr_buf,
  input  logic        o_spm_wr_bank,
  input  logic [9:0]  o_spm_wr_addr,
  input  logic [31:0] o_spm_wr_data,
  input  logic        i_spm_wr_ready,

  // Cổng đọc scratchpad (C)
  input  logic        o_spm_rd_valid,
  input  logic        o_spm_rd_bank,
  input  logic [9:0]  o_spm_rd_addr,
  input  logic        i_spm_rd_ready,
  input  logic        i_spm_rd_rvalid,
  input  logic [31:0] i_spm_rd_rdata,

  // AXI4 master kênh đọc (AR, R)
  input  logic [31:0] m_axi_araddr,
  input  logic [7:0]  m_axi_arlen,
  input  logic [2:0]  m_axi_arsize,
  input  logic [1:0]  m_axi_arburst,
  input  logic        m_axi_arvalid,
  input  logic        m_axi_arready,
  input  logic [31:0] m_axi_rdata,
  input  logic [1:0]  m_axi_rresp,
  input  logic        m_axi_rlast,
  input  logic        m_axi_rvalid,
  input  logic        m_axi_rready,

  // AXI4 master kênh ghi (AW, W, B)
  input  logic [31:0] m_axi_awaddr,
  input  logic [7:0]  m_axi_awlen,
  input  logic [2:0]  m_axi_awsize,
  input  logic [1:0]  m_axi_awburst,
  input  logic        m_axi_awvalid,
  input  logic        m_axi_awready,
  input  logic [31:0] m_axi_wdata,
  input  logic [3:0]  m_axi_wstrb,
  input  logic        m_axi_wlast,
  input  logic        m_axi_wvalid,
  input  logic        m_axi_wready,
  input  logic [1:0]  m_axi_bresp,
  input  logic        m_axi_bvalid,
  input  logic        m_axi_bready
);
  timeunit 1ns;
  timeprecision 1ps;

  `include "sva/dma_sva_trackers.svh"
  `include "sva/dma_sva_rules.svh"

endmodule
/* verilator tracing_on */
