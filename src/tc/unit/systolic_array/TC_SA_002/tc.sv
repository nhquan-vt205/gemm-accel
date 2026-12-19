// Vplan TC_SA_002: cycle counts of spec table 6-2.
// job 0..4 = (32,32,32) 534, (20,12,8) 66, (8,8,4) 26, (2,4,4) 20, (1,4,4) 19.
task automatic run_tc();
  for (int j = 0; j < n_jobs; j++) begin
    run_job(j);
    step_idle(3);
  end
endtask
