// Vplan TC_SA_008: i_soft_clr at different phases of a (16,16,8) task (done = 55):
// job 0 early ISSUE, job 1 ISSUE + first drain, job 2 last-tile drain (after the last read),
// job 3 o_pe_done delay line (after final), job 4 in the o_pe_done cycle.
// After each clear: no row, no read, o_busy = 0; job 5 then runs normally.
task automatic run_tc();
  int at[5];
  at = '{3, 20, 45, jobs[3].done - 4, jobs[4].done};
  for (int j = 0; j < 5; j++) begin
    start_job(j);
    soft_clear_at(at[j]);
  end
  run_job(5);
endtask
