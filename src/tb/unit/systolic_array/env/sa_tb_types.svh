// =============================================================================
// env/sa_tb_types.svh — TB state, cycle counter, log/check helpers, records
// Included inside module tb_gemm_systolic_array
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
  bit    proto_chk_en = 1'b0;       // monitors and SVA on after the first reset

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
    input string detail
  );
    checks++;
    if (!pass) errors++;
    if (!pass || verbose)
      $display("[t = %10s] [%-22s] %s | %s | %s", $sformatf("%0t", $time), action, ctx, detail,
               pass ? "PASS" : "FAIL");
  endtask

  task automatic log_info(input string action, input string ctx, input string detail);
    if (verbose)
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

  // ---------------------------------------------------------------------------
  // 3. Records
  // ---------------------------------------------------------------------------
  // one expected row segment (job<j>_exp.txt line)
  typedef struct {
    int           cyc;        // job cycle of o_row_valid
    int           idx;
    int           col;
    logic [7:0]   mask;
    logic [255:0] data;       // lane c at [32c +: 32], 0 on masked-off lanes
  } sa_seg_t;

  // one job (jobs.txt line)
  typedef struct packed {
    int m, n, k;
    int done;                 // job cycle of o_pe_done
    int rows;                 // number of row segments
    int gap;                  // idle cycles before start (default_tc)
    int clr;                  // -1 or job cycle of i_soft_clr (default_tc)
  } sa_job_t;
