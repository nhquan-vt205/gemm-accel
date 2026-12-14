// =============================================================================
// sva/vpu_sva_checker.sv — Module Black-box SVA & Coverage cho gemm_vpu
//
// Tổ chức bên trong thư mục sva/:
//   - vpu_sva_trackers.svh : Gương pipeline 4 tầng & bộ đếm coverage
//   - vpu_sva_rules.svh    : Các luật assert property (AS-01..AS-06, BB-01..BB-07)
// =============================================================================
/* verilator tracing_off */
module vpu_sva_checker #(
  parameter int P          = 8,
  parameter int MUL_STAGES = 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              chk_en,
  input  logic              i_soft_clr,

  input  logic              i_post_en,
  input  logic              i_relu_en,
  input  logic [31:0]       i_quant_m0,
  input  logic [4:0]        i_quant_shift,

  input  logic              i_row_valid,
  input  logic [4:0]        i_row_idx,
  input  logic [4:0]        i_row_col,
  input  logic [32*P-1:0]   i_row_data,
  input  logic [P-1:0]      i_row_mask,

  input  logic              o_bias_rd_en,
  input  logic [4:0]        o_bias_rd_col,
  input  logic [32*P-1:0]   i_bias_rd_data,

  input  logic              o_c_wr_en,
  input  logic              o_c_wr_fmt,
  input  logic [4:0]        o_c_wr_row,
  input  logic [4:0]        o_c_wr_col,
  input  logic [32*P-1:0]   o_c_wr_data,
  input  logic [P-1:0]      o_c_wr_mask
);
  timeunit 1ns;
  timeprecision 1ps;

  localparam int LAT = 3 + MUL_STAGES;

  logic _unused_sva_data;
  assign _unused_sva_data = &{1'b0, i_row_data[0], i_bias_rd_data[0], 1'b0};

  `include "sva/vpu_sva_trackers.svh"
  `include "sva/vpu_sva_rules.svh"

endmodule
/* verilator tracing_on */
