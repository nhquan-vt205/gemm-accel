// Vplan TC_SA_011: idle after reset. Without i_pe_start the array stays quiet even when
// i_matrix_dim changes (AS-05 only applies while busy); then job 0 runs normally.
task automatic run_tc();
  step_idle(20);
  repeat (10) begin
    i_matrix_dim = {8'd0, 8'($urandom_range(1, 32)), 8'($urandom_range(1, 32)), 8'($urandom_range(1, 32))};
    step_idle(3);
  end
  run_job(0);
endtask
