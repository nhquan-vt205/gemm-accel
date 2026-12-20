// Data TC (random_s*): play stim.txt, the scoreboard checks exp.txt every cycle.
// No module/initial here: this task is included in the harness scope.
task automatic run_tc();
  run_stim();
endtask
