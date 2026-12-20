// =============================================================================
// api/sa_tb_scoreboard.svh — exact-cycle scoreboard and job runners
// Included inside module tb_gemm_systolic_array
//
// Expected values come from the Python model (job<j>_exp.txt, jobs.txt); the read
// schedule comes from spec par 6-3 (read k of tile n at S_n + k, S_n = 1 + n*I).
// Checkers (vplan sec 2): CHK-RD, CHK-BUSY, CHK-ROW, CHK-DONE, CHK-CLR, CHK-JOB.
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Monitor: samples job cycle `rel` at the rising edge that ends it
  // ---------------------------------------------------------------------------
  function automatic bit exp_busy(input int rel);
    return active && rel >= 1 && rel <= exp_done;
  endfunction

  // CHK-RD: read enable and address against the schedule
  task automatic sb_check_read(input int rel);
    bit exp_rd;
    int n, k, i0, j0;
    exp_rd = 1'b0; k = 0; i0 = 0; j0 = 0;
    if (active && rel >= 1) begin
      n  = (rel - 1) / I;
      k  = (rel - 1) % I;
      exp_rd = (n < NT) && (k < K);
      i0 = 8 * (n / TN);
      j0 = 8 * (n % TN);
    end
    if (o_a_rd_en !== exp_rd)
      log_check(1'b0, "rd: enable", $sformatf("job=%0d rel=%0d", cur_job, rel),
                $sformatf("o_a_rd_en exp=%0b act=%0b", exp_rd, o_a_rd_en));
    else if (exp_rd) begin
      reads_seen++;
      if (o_a_rd_row !== 5'(i0) || o_b_rd_col !== 5'(j0) || o_a_rd_k !== 5'(k) || o_b_rd_k !== 5'(k))
        log_check(1'b0, "rd: address", $sformatf("job=%0d rel=%0d", cur_job, rel),
                  $sformatf("row/col/k exp=%0d/%0d/%0d act a=%0d/%0d b=%0d/%0d",
                            i0, j0, k, o_a_rd_row, o_a_rd_k, o_b_rd_col, o_b_rd_k));
    end
  endtask

  // CHK-ROW: next expected segment, data compared on mask lanes only
  task automatic sb_check_row(input int rel);
    sa_seg_t e;
    bit      ok_d;
    string   ctx;
    if (o_row_valid === 1'b0) return;
    if (!active || exp_q.size() == 0 || o_row_valid !== 1'b1) begin
      log_check(1'b0, "row: unexpected", $sformatf("job=%0d rel=%0d", cur_job, rel),
                $sformatf("o_row_valid=%0b o_row_idx=%0d o_row_col=%0d", o_row_valid, o_row_idx, o_row_col));
      return;
    end
    e = exp_q.pop_front();
    rows_seen++;
    ok_d = 1'b1;
    for (int c = 0; c < P; c++)
      if (e.mask[c] && o_row_data[32*c +: 32] !== e.data[32*c +: 32]) ok_d = 1'b0;
    ctx = $sformatf("job=%0d rel=%0d", cur_job, rel);
    log_check(rel == e.cyc, "row: cycle", $sformatf("job=%0d i=%0d", cur_job, e.idx),
              $sformatf("o_row_valid cycle exp=%0d act=%0d", e.cyc, rel));
    log_check(o_row_idx === 5'(e.idx), "row: idx", ctx, $sformatf("o_row_idx exp=%0d act=%0d", e.idx, o_row_idx));
    log_check(o_row_col === 5'(e.col), "row: col", ctx, $sformatf("o_row_col exp=%0d act=%0d", e.col, o_row_col));
    log_check(o_row_mask === e.mask, "row: mask", ctx, $sformatf("o_row_mask exp=%b act=%b", e.mask, o_row_mask));
    log_check(ok_d, "row: data", $sformatf("%s i=%0d j0=%0d", ctx, e.idx, e.col),
              $sformatf("o_row_data exp=%h act=%h", e.data, o_row_data));
  endtask

  // CHK-DONE: exact cycle (table 6-1 / D-06), after all rows
  task automatic sb_check_done(input int rel);
    bit ok;
    if (o_pe_done === 1'b0) return;
    ok = (o_pe_done === 1'b1) && active && (rel == exp_done);
    log_check(ok, "done: cycle", $sformatf("job=%0d", cur_job),
              $sformatf("o_pe_done cycle exp=%0d act=%0d", active ? exp_done : -1, rel));
    if (ok) begin
      done_seen++;
      check_eq_int(0, exp_q.size(), "done: rows drained", $sformatf("job=%0d", cur_job), "rows left");
    end
  endtask

  always @(posedge clk) begin
    int rel;
    rel = cyc - t0;
    if (rst_n && proto_chk_en) begin
      sb_check_read(rel);
      // CHK-BUSY
      if (o_busy !== exp_busy(rel))
        log_check(1'b0, "busy", $sformatf("job=%0d rel=%0d", cur_job, rel),
                  $sformatf("o_busy exp=%0b act=%0b", exp_busy(rel), o_busy));
      sb_check_row(rel);
      sb_check_done(rel);
      if (active && rel == exp_done) active = 1'b0;
      // CHK-CLR: from the next cycle nothing of this job may appear
      if (i_soft_clr === 1'b1 && active) begin
        log_info("soft clear", $sformatf("job=%0d rel=%0d", cur_job, rel),
                 $sformatf("rows seen=%0d dropped=%0d", rows_seen, exp_q.size()));
        exp_q.delete();
        active = 1'b0;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Job runners (CHK-JOB)
  // ---------------------------------------------------------------------------
  // wait for o_pe_done of the current job, then check it is complete
  task automatic wait_done();
    int j;
    j = cur_job;
    while (active && (cyc - t0) <= exp_done + 2) @(negedge clk);
    log_check(done_seen == 1 && rows_seen == jobs[j].rows && exp_q.size() == 0, "job: complete",
              $sformatf("job=%0d", j),
              $sformatf("done exp=1 act=%0d | rows exp=%0d act=%0d", done_seen, jobs[j].rows, rows_seen));
  endtask

  task automatic run_job(input int j);
    start_job(j);
    wait_done();
  endtask

  // every job of jobs.txt with its gap and soft-clear columns (data TCs)
  task automatic run_all_jobs();
    for (int j = 0; j < n_jobs; j++) begin
      wait_idle();
      step_idle(jobs[j].gap);
      if (jobs[j].clr < 0) begin
        run_job(j);
      end else begin
        start_job(j);
        soft_clear_at(jobs[j].clr, 5);
      end
    end
    step_idle(10);
  endtask
