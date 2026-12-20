// =============================================================================
// tb_gemm_local_sram.sv — unit harness of gemm_local_sram
// Vplan : docs/verification/local_sram_vplan.md
// Data  : model/gen/gen_local_sram_tc.py (expected from model/gemm_sram_model.py)
//
// Directory src/tb/unit/local_sram/:
//   ├── env/
//   │   ├── spm_tb_types.svh      : TB state, cycle counter, log/check helpers, records
//   │   └── spm_tb_data.svh       : TC data (stim.txt, exp.txt)
//   ├── sva/
//   │   ├── spm_sva_checker.sv    : black-box SVA checker module
//   │   ├── spm_sva_trackers.svh  : AS-02 terms, previous-cycle state, coverage counters
//   │   └── spm_sva_rules.svh     : AS-01 ... AS-06, BB-01 ... BB-03, cover properties
//   ├── api/
//   │   ├── spm_tb_driver.svh     : reset, idle, per-cycle stimulus player (run_stim)
//   │   └── spm_tb_scoreboard.svh : exact-cycle output checker against exp.txt
//   └── default_tc/
//       └── tc.sv                 : data TC runner (run_stim)
//
// Cycle convention: cycle t = interval after the t-th rising edge. Drivers change
// inputs at the falling edge; the scoreboard samples at the rising edge that ends a
// cycle (before NBA), so inputs and registered outputs of the same cycle are seen
// together. Stimulus cycle n = line n of stim.txt and exp.txt.
// =============================================================================
module tb_gemm_local_sram;
  timeunit 1ns;
  timeprecision 1ps;

  parameter int CLK_HALF_NS = 5;
  localparam int P = 8;

  // ---------------------------------------------------------------------------
  // 1. DUT signals
  // ---------------------------------------------------------------------------
  logic              clk              = 1'b0;
  logic              rst_n            = 1'b1;   // power-on reset below makes the falling edge
  logic              i_soft_clr       = 1'b0;
  logic              i_dw_valid       = 1'b0;
  logic [1:0]        i_dw_buf         = '0;
  logic              i_dw_bank        = 1'b0;
  logic [9:0]        i_dw_addr        = '0;
  logic [31:0]       i_dw_data        = '0;
  logic              o_dw_ready;
  logic              i_dr_valid       = 1'b0;
  logic              i_dr_bank        = 1'b0;
  logic [9:0]        i_dr_addr        = '0;
  logic              o_dr_ready;
  logic              o_dr_rvalid;
  logic [31:0]       o_dr_rdata;
  logic              i_comp_bank_a    = 1'b0;
  logic              i_comp_bank_b    = 1'b0;
  logic              i_comp_bank_bias = 1'b0;
  logic              i_comp_bank_c    = 1'b0;
  logic              i_comp_active    = 1'b0;
  logic              i_a_rd_en        = 1'b0;
  logic [4:0]        i_a_rd_row       = '0;
  logic [4:0]        i_a_rd_k         = '0;
  logic [8*P-1:0]    o_a_rd_data;
  logic              i_b_rd_en        = 1'b0;
  logic [4:0]        i_b_rd_k         = '0;
  logic [4:0]        i_b_rd_col       = '0;
  logic [8*P-1:0]    o_b_rd_data;
  logic              i_bias_rd_en     = 1'b0;
  logic [4:0]        i_bias_rd_col    = '0;
  logic [32*P-1:0]   o_bias_rd_data;
  logic              i_c_wr_en        = 1'b0;
  logic              i_c_wr_fmt       = 1'b0;
  logic [4:0]        i_c_wr_row       = '0;
  logic [4:0]        i_c_wr_col       = '0;
  logic [32*P-1:0]   i_c_wr_data      = '0;
  logic [P-1:0]      i_c_wr_mask      = '0;
  logic              stim_xc          = 1'b0;   // AS-02 conflict intended (stim.txt)

  // ---------------------------------------------------------------------------
  // 2. DUT & clock
  // ---------------------------------------------------------------------------
  gemm_local_sram #(
    .P (P)
  ) dut (
    .clk              (clk),
    .rst_n            (rst_n),
    .i_soft_clr       (i_soft_clr),
    .i_dw_valid       (i_dw_valid),
    .i_dw_buf         (i_dw_buf),
    .i_dw_bank        (i_dw_bank),
    .i_dw_addr        (i_dw_addr),
    .i_dw_data        (i_dw_data),
    .o_dw_ready       (o_dw_ready),
    .i_dr_valid       (i_dr_valid),
    .i_dr_bank        (i_dr_bank),
    .i_dr_addr        (i_dr_addr),
    .o_dr_ready       (o_dr_ready),
    .o_dr_rvalid      (o_dr_rvalid),
    .o_dr_rdata       (o_dr_rdata),
    .i_comp_bank_a    (i_comp_bank_a),
    .i_comp_bank_b    (i_comp_bank_b),
    .i_comp_bank_bias (i_comp_bank_bias),
    .i_comp_bank_c    (i_comp_bank_c),
    .i_comp_active    (i_comp_active),
    .i_a_rd_en        (i_a_rd_en),
    .i_a_rd_row       (i_a_rd_row),
    .i_a_rd_k         (i_a_rd_k),
    .o_a_rd_data      (o_a_rd_data),
    .i_b_rd_en        (i_b_rd_en),
    .i_b_rd_k         (i_b_rd_k),
    .i_b_rd_col       (i_b_rd_col),
    .o_b_rd_data      (o_b_rd_data),
    .i_bias_rd_en     (i_bias_rd_en),
    .i_bias_rd_col    (i_bias_rd_col),
    .o_bias_rd_data   (o_bias_rd_data),
    .i_c_wr_en        (i_c_wr_en),
    .i_c_wr_fmt       (i_c_wr_fmt),
    .i_c_wr_row       (i_c_wr_row),
    .i_c_wr_col       (i_c_wr_col),
    .i_c_wr_data      (i_c_wr_data),
    .i_c_wr_mask      (i_c_wr_mask)
  );

  always #(CLK_HALF_NS) clk = ~clk;

  // power-on reset: falling edge before the first rising edge, so no SVA sees X state
  initial #1 rst_n = 1'b0;

  // ---------------------------------------------------------------------------
  // 3. Environment (env/)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "env/spm_tb_types.svh"
  `include "env/spm_tb_data.svh"
  /* verilator tracing_on */

  // ---------------------------------------------------------------------------
  // 4. SVA checker & coverage (sva/)
  // ---------------------------------------------------------------------------
  spm_sva_checker u_sva (
    .clk              (clk),
    .rst_n            (rst_n),
    .chk_en           (proto_chk_en),
    .xc               (stim_xc),
    .i_soft_clr       (i_soft_clr),
    .i_dw_valid       (i_dw_valid),
    .i_dw_buf         (i_dw_buf),
    .i_dw_bank        (i_dw_bank),
    .i_dw_addr        (i_dw_addr),
    .o_dw_ready       (o_dw_ready),
    .i_dr_valid       (i_dr_valid),
    .i_dr_bank        (i_dr_bank),
    .i_dr_addr        (i_dr_addr),
    .o_dr_ready       (o_dr_ready),
    .o_dr_rvalid      (o_dr_rvalid),
    .i_comp_bank_a    (i_comp_bank_a),
    .i_comp_bank_b    (i_comp_bank_b),
    .i_comp_bank_bias (i_comp_bank_bias),
    .i_comp_bank_c    (i_comp_bank_c),
    .i_comp_active    (i_comp_active),
    .i_a_rd_en        (i_a_rd_en),
    .i_a_rd_row       (i_a_rd_row),
    .i_b_rd_en        (i_b_rd_en),
    .i_b_rd_col       (i_b_rd_col),
    .i_bias_rd_en     (i_bias_rd_en),
    .i_bias_rd_col    (i_bias_rd_col),
    .i_c_wr_en        (i_c_wr_en),
    .i_c_wr_fmt       (i_c_wr_fmt),
    .i_c_wr_col       (i_c_wr_col),
    .i_c_wr_data      (i_c_wr_data),
    .i_c_wr_mask      (i_c_wr_mask)
  );

  // ---------------------------------------------------------------------------
  // 5. Driver API, scoreboard (api/) & testcase (tc.sv)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "api/spm_tb_driver.svh"
  `include "api/spm_tb_scoreboard.svh"
  `include "tc.sv"

  // ---------------------------------------------------------------------------
  // 6. Main entry, watchdog & waveform dump
  // ---------------------------------------------------------------------------
  initial begin
    int id_start;
    $timeformat(-9, 0, " ns", 0);
    if (CLK_HALF_NS < 5) $fatal(1, "TEST FAILED: CLK_HALF_NS must be >= 5");
    if (!$value$plusargs("TC_DIR=%s", tc_dir)) $fatal(1, "TEST FAILED: missing TC_DIR");
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    if (!$value$plusargs("VERBOSE=%d", verbose)) verbose = 1;
    id_start = 0;
    for (int i = 0; i < tc_dir.len(); i++)
      if (tc_dir[i] == "/") id_start = i + 1;
    tc_id = tc_dir.substr(id_start, tc_dir.len() - 1);
    $display("[TC] %s (P=%0d SEED=%0d)", tc_id, P, seed);

    load_stim();
    apply_reset(3);
    run_tc();
    step_idle(3);

    u_sva.print_cov_summary();
    errors += u_sva.sva_errors;
    $display("[summary] cycles=%0d checks=%0d errors=%0d sva_errors=%0d reads(A/B/BIAS/C)=%0d/%0d/%0d/%0d",
             stim.size(), checks, errors, u_sva.sva_errors, n_chk_a, n_chk_b, n_chk_bias, n_chk_dr);
    if (errors != 0 || checks == 0) begin
      $display("TEST FAILED: checks=%0d errors=%0d (sva_errors=%0d)", checks, errors, u_sva.sva_errors);
      $fatal(1, "checker failure");
    end
    $display("TEST PASSED (%s)", tc_id);
    $finish;
  end

  initial begin
    int wdog_ns;
    if (!$value$plusargs("WDOG_NS=%d", wdog_ns)) wdog_ns = 2_000_000;
    #(wdog_ns * 1ns);
    $display("TEST FAILED: TIMEOUT local_sram watchdog");
    $fatal(1, "watchdog");
  end
  /* verilator tracing_on */

  `ifdef WAVES
  initial begin
    $dumpfile("waves.fst");
    $dumpvars(0, dut);
  end
  `endif
endmodule
