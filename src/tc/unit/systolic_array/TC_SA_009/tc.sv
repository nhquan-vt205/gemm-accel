// Vplan TC_SA_009: asynchronous rst_n during a task (ISSUE, then drain).
// Flags clear immediately; after release the array is idle and job 2 runs normally.
task automatic run_tc();
  start_job(0);
  reset_at(20);
  start_job(1);
  reset_at(47);
  run_job(2);
endtask
