// =============================================================================
// tb_gemm_systolic_array.sv — unit harness of gemm_systolic_array
// Vplan : docs/verification/systolic_array_vplan.md
// Data  : model/gen/gen_systolic_array_tc.py
//
// Directory src/tb/unit/systolic_array/:
//   ├── env/
//   │   ├── sa_tb_types.svh       : TB state, cycle counter, log/check helpers, records
//   │   └── sa_tb_data.svh        : TC data (jobs.txt, job<j>_*.hex/_exp.txt), current job
//   ├── bfm/
//   │   └── sa_tb_sram_bfm.svh    : A/B SRAM read BFM (latency 1, X outside the matrix)
//   ├── sva/
//   │   ├── sa_sva_checker.sv     : black-box SVA checker module (+ drain final flag for AS-08)
//   │   ├── sa_sva_trackers.svh   : busy/start/done mirrors, history, coverage counters
//   │   └── sa_sva_rules.svh      : AS-02/05/06/07/08/09 and BB-01..BB-06, cover properties
//   ├── api/
//   │   ├── sa_tb_driver.svh      : reset, start, soft clear, spurious start, waits
//   │   └── sa_tb_scoreboard.svh  : exact-cycle scoreboard (reads, busy, rows, done), job runners
//   └── default_tc/
//       └── tc.sv                 : data TC runner (all jobs of jobs.txt)
//
// Cycle convention: cycle t = interval after the t-th rising edge. Drivers change
// inputs at the falling edge; monitors sample at the rising edge that ends a cycle
// (before NBA), so inputs and registered outputs of the same cycle are seen together.
// Job cycle 0 = cycle with i_pe_start = 1 (spec table 6-1).
// =============================================================================
module tb_gemm_systolic_array;
  timeunit 1ns;
  timeprecision 1ps;

  parameter int CLK_HALF_NS = 5;
  localparam int P     = 8;
  localparam int L_VPU = gemm_pkg::VPU_LATENCY;

  // ---------------------------------------------------------------------------
  // 1. DUT signals
  // ---------------------------------------------------------------------------
  logic              clk          = 1'b0;
  logic              rst_n        = 1'b1;     // power-on reset below makes the falling edge
  logic              i_soft_clr   = 1'b0;
  logic              i_pe_start   = 1'b0;
  logic [31:0]       i_matrix_dim = '0;
  logic              o_pe_done;
  logic              o_busy;
  logic              o_a_rd_en;
  logic [4:0]        o_a_rd_row;
  logic [4:0]        o_a_rd_k;
  logic [8*P-1:0]    i_a_rd_data;
  logic              o_b_rd_en;
  logic [4:0]        o_b_rd_k;
  logic [4:0]        o_b_rd_col;
  logic [8*P-1:0]    i_b_rd_data;
  logic              o_row_valid;
  logic [4:0]        o_row_idx;
  logic [4:0]        o_row_col;
  logic [32*P-1:0]   o_row_data;
  logic [P-1:0]      o_row_mask;

  // ---------------------------------------------------------------------------
  // 2. DUT & clock
  // ---------------------------------------------------------------------------
  gemm_systolic_array #(
    .P     (P),
    .L_VPU (L_VPU)
  ) dut (
    .clk          (clk),
    .rst_n        (rst_n),
    .i_soft_clr   (i_soft_clr),
    .i_pe_start   (i_pe_start),
    .o_pe_done    (o_pe_done),
    .o_busy       (o_busy),
    .i_matrix_dim (i_matrix_dim),
    .o_a_rd_en    (o_a_rd_en),
    .o_a_rd_row   (o_a_rd_row),
    .o_a_rd_k     (o_a_rd_k),
    .i_a_rd_data  (i_a_rd_data),
    .o_b_rd_en    (o_b_rd_en),
    .o_b_rd_k     (o_b_rd_k),
    .o_b_rd_col   (o_b_rd_col),
    .i_b_rd_data  (i_b_rd_data),
    .o_row_valid  (o_row_valid),
    .o_row_idx    (o_row_idx),
    .o_row_col    (o_row_col),
    .o_row_data   (o_row_data),
    .o_row_mask   (o_row_mask)
  );

  always #(CLK_HALF_NS) clk = ~clk;

  // power-on reset: falling edge before the first rising edge, so no SVA sees X state
  initial #1 rst_n = 1'b0;

  // ---------------------------------------------------------------------------
  // 3. Environment (env/) & SRAM BFM (bfm/)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "env/sa_tb_types.svh"
  `include "env/sa_tb_data.svh"
  `include "bfm/sa_tb_sram_bfm.svh"
  /* verilator tracing_on */

  // ---------------------------------------------------------------------------
  // 4. SVA checker & coverage (sva/)
  // ---------------------------------------------------------------------------
  sa_sva_checker #(
    .P     (P),
    .L_VPU (L_VPU)
  ) u_sva (
    .clk          (clk),
    .rst_n        (rst_n),
    .chk_en       (proto_chk_en),
    .i_soft_clr   (i_soft_clr),
    .i_pe_start   (i_pe_start),
    .o_pe_done    (o_pe_done),
    .o_busy       (o_busy),
    .i_matrix_dim (i_matrix_dim),
    .o_a_rd_en    (o_a_rd_en),
    .o_a_rd_row   (o_a_rd_row),
    .o_a_rd_k     (o_a_rd_k),
    .o_b_rd_en    (o_b_rd_en),
    .o_b_rd_k     (o_b_rd_k),
    .o_b_rd_col   (o_b_rd_col),
    .o_row_valid  (o_row_valid),
    .o_row_idx    (o_row_idx),
    .o_row_col    (o_row_col),
    .o_row_mask   (o_row_mask),
    .final_row    (dut.final_row)        // internal drain flag, only for AS-08
  );

  // ---------------------------------------------------------------------------
  // 5. Driver API, scoreboard (api/) & testcase (tc.sv)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "api/sa_tb_driver.svh"
  `include "api/sa_tb_scoreboard.svh"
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
    $display("[TC] %s (P=%0d L_VPU=%0d SEED=%0d)", tc_id, P, L_VPU, seed);

    load_jobs();
    apply_reset(3);
    run_tc();
    step_idle(5);

    u_sva.print_cov_summary();
    errors += u_sva.sva_errors;
    $display("[summary] jobs=%0d checks=%0d errors=%0d sva_errors=%0d spurious_starts=%0d",
             n_jobs, checks, errors, u_sva.sva_errors, spurious);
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
    $display("TEST FAILED: TIMEOUT systolic_array watchdog");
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
