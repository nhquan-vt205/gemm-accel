// Data TC (random_s*): run every job of jobs.txt with its gap and soft-clear columns.
// No module/initial here: this task is included in the harness scope.
task automatic run_tc();
  run_all_jobs();
endtask
