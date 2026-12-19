// Vplan TC_SA_007: i_pe_start while o_busy = 1 is ignored (spec par 3-2).
// Spurious starts at cycle 1, during ISSUE, during drain and in the o_pe_done cycle.
// AS-01 reports each spurious start by design (Verilator needs +verilator+error+limit).
task automatic run_tc();
  start_job(0);
  spurious_start_at(1);
  spurious_start_at(10);
  spurious_start_at(jobs[0].done - 8);
  spurious_start_at(jobs[0].done);
  wait_done();
  run_job(1);
endtask
