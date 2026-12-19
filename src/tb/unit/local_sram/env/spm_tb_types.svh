// =============================================================================
// env/spm_tb_types.svh — TB state, cycle counter, log/check helpers, records
// Included inside module tb_gemm_local_sram
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Global TB state and cycle counter
  // ---------------------------------------------------------------------------
  string tc_dir;
  string tc_id;
  int    seed         = 1;
  int    verbose      = 1;          // +VERBOSE=0: print FAIL lines only
  int    checks       = 0;
  int    errors       = 0;
  int    cyc          = 0;          // number of the current cycle
  bit    proto_chk_en = 1'b0;       // scoreboard and SVA on after the power-on reset

  always @(posedge clk) begin
    cyc <= cyc + 1;
  end

  // ---------------------------------------------------------------------------
  // 2. Log / check helpers
  //    [t = ...] [action] ctx | detail | PASS/FAIL  (README log format)
  // ---------------------------------------------------------------------------
  task automatic log_check(
    input bit    pass,
    input string action,
    input string ctx,
    input string detail,
    input bit    quiet = 1'b0         // 1: print only on FAIL (per-cycle housekeeping)
  );
    checks++;
    if (!pass) errors++;
    if (!pass || (verbose != 0 && !quiet))
      $display("[t = %10s] [%-22s] %s | %s | %s", $sformatf("%0t", $time), action, ctx, detail,
               pass ? "PASS" : "FAIL");
  endtask

  task automatic log_info(input string action, input string ctx, input string detail);
    if (verbose != 0)
      $display("[t = %10s] [%-22s] %s | %s", $sformatf("%0t", $time), action, ctx, detail);
  endtask

  task automatic check_eq_int(
    input int    exp,
    input int    act,
    input string action,
    input string ctx,
    input string sig_name
  );
    log_check(act == exp, action, ctx, $sformatf("%s exp=%0d act=%0d", sig_name, exp, act));
  endtask

  // scenario intent of a directed TC: a coverage counter reached at least `min`
  task automatic expect_cov(input string name, input int act, input int min);
    log_check(act >= min, "coverage", tc_id, $sformatf("%s exp>=%0d act=%0d", name, min, act));
  endtask

  // ---------------------------------------------------------------------------
  // 3. Records (one line of stim.txt / exp.txt, format_version 1)
  // ---------------------------------------------------------------------------
  typedef struct packed {
    logic         rst;          // rst_n = 0 in this cycle
    logic         clr;
    logic         dw_v;
    logic [1:0]   dw_buf;
    logic         dw_bank;
    logic [9:0]   dw_addr;
    logic [31:0]  dw_data;
    logic         dr_v;
    logic         dr_bank;
    logic [9:0]   dr_addr;
    logic         cb_a, cb_b, cb_bias, cb_c;
    logic         act;
    logic         a_en;
    logic [4:0]   a_row, a_k;
    logic         b_en;
    logic [4:0]   b_k, b_col;
    logic         bias_en;
    logic [4:0]   bias_col;
    logic         c_en;
    logic         c_fmt;
    logic [4:0]   c_row, c_col;
    logic [7:0]   c_mask;
    logic [255:0] c_data;
    logic         xc;           // AS-02 conflict intended (D-12 test)
  } spm_cmd_t;

  typedef struct packed {
    logic [7:0]   a_m;          // known byte lanes of o_a_rd_data
    logic [63:0]  a_d;
    logic [7:0]   b_m;
    logic [63:0]  b_d;
    logic [7:0]   bias_m;       // known word lanes of o_bias_rd_data
    logic [255:0] bias_d;
    logic         rv;           // o_dr_rvalid
    logic [3:0]   dr_m;         // known bytes of o_dr_rdata (rv = 1)
    logic [31:0]  dr_d;
  } spm_exp_t;
