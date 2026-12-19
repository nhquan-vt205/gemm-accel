// Vplan TC_SA_006: back-to-back tasks. Each i_pe_start is driven in the cycle right
// after o_pe_done (first cycle with o_busy = 0); results must not mix between tasks.
task automatic run_tc();
  for (int j = 0; j < n_jobs; j++)
    run_job(j);
endtask
