// =============================================================================
// sva/spm_sva_checker.sv — black-box SVA & coverage checker of gemm_local_sram
//
// Inside sva/:
//   - spm_sva_trackers.svh : conflict terms, previous-cycle state, coverage counters
//   - spm_sva_rules.svh    : AS-01 ... AS-06, BB-01 ... BB-03, cover properties
//
// Only DUT ports are observed, plus xc (stim.txt: AS-02 conflict intended in this
// cycle, TC_SPM_008). AS-02 fails only when the conflict differs from xc.
// A failure calls sva_fail(); the harness adds sva_errors to its error count, so an
// SVA failure fails the test on every simulator.
// =============================================================================
/* verilator tracing_off */
module spm_sva_checker (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          chk_en,
  input  logic          xc,
  input  logic          i_soft_clr,
  input  logic          i_dw_valid,
  input  logic [1:0]    i_dw_buf,
  input  logic          i_dw_bank,
  input  logic [9:0]    i_dw_addr,
  input  logic          o_dw_ready,
  input  logic          i_dr_valid,
  input  logic          i_dr_bank,
  input  logic [9:0]    i_dr_addr,
  input  logic          o_dr_ready,
  input  logic          o_dr_rvalid,
  input  logic          i_comp_bank_a,
  input  logic          i_comp_bank_b,
  input  logic          i_comp_bank_bias,
  input  logic          i_comp_bank_c,
  input  logic          i_comp_active,
  input  logic          i_a_rd_en,
  input  logic [4:0]    i_a_rd_row,
  input  logic          i_b_rd_en,
  input  logic [4:0]    i_b_rd_col,
  input  logic          i_bias_rd_en,
  input  logic [4:0]    i_bias_rd_col,
  input  logic          i_c_wr_en,
  input  logic          i_c_wr_fmt,
  input  logic [4:0]    i_c_wr_col,
  input  logic [255:0]  i_c_wr_data,
  input  logic [7:0]    i_c_wr_mask
);
  timeunit 1ns;
  timeprecision 1ps;

  `include "sva/spm_sva_trackers.svh"
  `include "sva/spm_sva_rules.svh"

endmodule
/* verilator tracing_on */
