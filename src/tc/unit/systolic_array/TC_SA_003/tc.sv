// Vplan TC_SA_003: M and N not multiple of 8 (partial tiles: rows < 8, o_row_mask < 8'hFF).
// M = 1, 7, 9, 15, 17, 25, 31, 32 with N = 4, 12, 20, 28; K = 8.
task automatic run_tc();
  for (int j = 0; j < n_jobs; j++) begin
    run_job(j);
    step_idle(2);
  end
endtask
