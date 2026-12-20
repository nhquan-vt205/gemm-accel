// =============================================================================
// api/sa_tb_driver.svh — reset, start, soft clear, spurious start, waits
// Included inside module tb_gemm_systolic_array
//
// Every task starts and ends at a falling edge (drivers change inputs there).
// =============================================================================

  task automatic step_idle(input int n);
    repeat (n) @(negedge clk);
  endtask

  // wait until job cycle `rel` of the current job
  task automatic wait_rel(input int rel);
    while (cyc - t0 < rel) @(negedge clk);
  endtask

  // wait until o_busy = 0
  task automatic wait_idle(input int max_cycles = 2000);
    int n;
    n = 0;
    while (o_busy !== 1'b0 && n <= max_cycles) begin
      @(negedge clk);
      n++;
    end
    if (n > max_cycles) log_check(1'b0, "wait idle", $sformatf("job=%0d", cur_job), "o_busy stuck at 1");
  endtask

  // ---------------------------------------------------------------------------
  // Asynchronous reset: assert mid-cycle, flags must clear before the next edge
  // (spec par 7-1); expectations of a running job are dropped
  // ---------------------------------------------------------------------------
  task automatic apply_reset(input int hold_cycles = 3, input bit check_async = 1'b1);
    @(negedge clk);
    #1;
    proto_chk_en = 1'b0;
    rst_n        = 1'b0;
    i_pe_start   = 1'b0;
    i_soft_clr   = 1'b0;
    #1;
    if (check_async)
      log_check(o_busy === 1'b0 && o_pe_done === 1'b0 && o_row_valid === 1'b0 &&
                o_a_rd_en === 1'b0 && o_b_rd_en === 1'b0, "reset: async", "rst_n=0 (pre-posedge)",
                $sformatf("o_busy=%0b o_pe_done=%0b o_row_valid=%0b o_a_rd_en=%0b o_b_rd_en=%0b exp=0",
                          o_busy, o_pe_done, o_row_valid, o_a_rd_en, o_b_rd_en));
    exp_q.delete();
    active = 1'b0;
    repeat (hold_cycles) @(posedge clk);
    @(negedge clk);
    rst_n        = 1'b1;
    proto_chk_en = 1'b1;
  endtask

  // ---------------------------------------------------------------------------
  // i_pe_start for one cycle with job j, from the current falling edge.
  // with_clr = 1: i_soft_clr in the same cycle, clear wins (spec par 7-1)
  // ---------------------------------------------------------------------------
  task automatic start_job(input int j, input bit with_clr = 1'b0);
    load_job(j);
    t0         = cyc;
    exp_done   = jobs[j].done;
    done_seen  = 0;
    rows_seen  = 0;
    reads_seen = 0;
    i_matrix_dim = {8'd0, 8'(K), 8'(N), 8'(M)};
    i_pe_start   = 1'b1;
    i_soft_clr   = with_clr;
    active       = !with_clr;
    if (with_clr) exp_q.delete();
    log_info("start", $sformatf("job=%0d M=%0d N=%0d K=%0d", j, M, N, K),
             $sformatf("exp done=%0d rows=%0d%s", exp_done, jobs[j].rows, with_clr ? " (with soft clear)" : ""));
    @(negedge clk);
    i_pe_start = 1'b0;
    i_soft_clr = 1'b0;
  endtask

  // ---------------------------------------------------------------------------
  // i_soft_clr for one cycle at job cycle `rel`, then the array must stay quiet
  // (the scoreboard flags any row, read, done or busy of the cleared job)
  // ---------------------------------------------------------------------------
  task automatic soft_clear_at(input int rel, input int quiet_cycles = 20);
    int j, exp_n;
    j = cur_job;
    wait_rel(rel);
    i_soft_clr = 1'b1;
    @(negedge clk);
    i_soft_clr = 1'b0;
    step_idle(quiet_cycles);
    // a clear in the done cycle itself comes after that o_pe_done (register output)
    exp_n = (rel >= jobs[j].done) ? 1 : 0;
    check_eq_int(exp_n, done_seen, "soft clear: done", $sformatf("job=%0d clr@%0d", j, rel), "o_pe_done count");
  endtask

  // asynchronous reset in job cycle `rel`
  task automatic reset_at(input int rel, input int hold_cycles = 3);
    wait_rel(rel - 1);
    apply_reset(hold_cycles);
    step_idle(10);
  endtask

  // i_pe_start while busy in job cycle `rel`: must be ignored (AS-01 fires by design)
  task automatic spurious_start_at(input int rel);
    wait_rel(rel);
    log_check(o_busy === 1'b1, "spurious start", $sformatf("job=%0d rel=%0d", cur_job, rel),
              $sformatf("o_busy exp=1 act=%0b (AS-01 report expected)", o_busy));
    i_pe_start = 1'b1;
    spurious++;
    @(negedge clk);
    i_pe_start = 1'b0;
  endtask
