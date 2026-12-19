// Vplan TC_SA_004: K range. K = 4 (I = 8, bubble slots), 8 (I = P), 12, 28, 32 (I = K), 16.
task automatic run_tc();
  for (int j = 0; j < n_jobs; j++) begin
    run_job(j);
    step_idle(2);
  end
endtask
