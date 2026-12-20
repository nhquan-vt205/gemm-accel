// Vplan TC_SA_010: i_pe_start and i_soft_clr in the same cycle: clear wins (spec par 7-1).
// No read, no row, no o_pe_done, o_busy stays 0; job 1 then runs normally.
task automatic run_tc();
  start_job(0, 1);
  step_idle(40);
  run_job(1);
endtask
