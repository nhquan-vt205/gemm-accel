// Vplan TC_SA_001: basic task (M, N, K) = (8, 8, 4), spec fig 6-1/6-2.
// Reads at cycles 1..4, rows at 14..21, o_pe_done at 26, o_busy = 1 in cycles 1..26.
task automatic run_tc();
  run_job(0);
endtask
