// Vplan TC_SA_005: INT8 extreme values with K = 32 (signed multiply, INT32 accumulate).
// job 0: all -128, job 1: all 127, job 2: A = -128 / B = 127, job 3: checkerboard -128/127.
task automatic run_tc();
  for (int j = 0; j < n_jobs; j++) begin
    run_job(j);
    step_idle(2);
  end
endtask
