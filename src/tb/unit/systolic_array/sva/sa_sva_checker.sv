// =============================================================================
// sva/sa_sva_checker.sv — black-box SVA & coverage checker of gemm_systolic_array
//
// Inside sva/:
//   - sa_sva_trackers.svh : busy/done mirrors, final/clear history, coverage counters
//   - sa_sva_rules.svh    : AS-02/05/06/07/08/09, BB-01..BB-06, cover properties
//
// Only DUT ports are observed, plus the drain final flag (final_row) for AS-08.
// AS-01 (start while busy) stays in the RTL only: TC_SA_007 triggers it on purpose.
// A failure calls sva_fail(); the harness adds sva_errors to its error count, so an
// SVA failure fails the test on every simulator.
// =============================================================================
/* verilator tracing_off */
module sa_sva_checker #(
  parameter int P     = 8,
  parameter int L_VPU = 4
) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          chk_en,
  input  logic          i_soft_clr,
  input  logic          i_pe_start,
  input  logic          o_pe_done,
  input  logic          o_busy,
  input  logic [31:0]   i_matrix_dim,
  input  logic          o_a_rd_en,
  input  logic [4:0]    o_a_rd_row,
  input  logic [4:0]    o_a_rd_k,
  input  logic          o_b_rd_en,
  input  logic [4:0]    o_b_rd_k,
  input  logic [4:0]    o_b_rd_col,
  input  logic          o_row_valid,
  input  logic [4:0]    o_row_idx,
  input  logic [4:0]    o_row_col,
  input  logic [P-1:0]  o_row_mask,
  input  logic          final_row
);
  timeunit 1ns;
  timeprecision 1ps;

  // task fields (i_matrix_dim is stable while busy, AS-05)
  logic [7:0] dim_m, dim_n, dim_k;
  assign dim_m = i_matrix_dim[7:0];
  assign dim_n = i_matrix_dim[15:8];
  assign dim_k = i_matrix_dim[23:16];

  `include "sva/sa_sva_trackers.svh"
  `include "sva/sa_sva_rules.svh"

endmodule
/* verilator tracing_on */
