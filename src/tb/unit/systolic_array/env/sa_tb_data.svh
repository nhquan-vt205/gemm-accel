// =============================================================================
// env/sa_tb_data.svh — TC data from the Python generator, current-job context
// Included inside module tb_gemm_systolic_array
//
// Files in TC_DIR (format_version 1, model/gen/gen_systolic_array_tc.py):
//   jobs.txt        j M N K done_cycle n_rows gap clr_cycle
//   job<j>_a.hex    32 x 256 bit: word i, byte k = A[i][k]
//   job<j>_b.hex    32 x 256 bit: word k, byte j = B[k][j]
//   job<j>_exp.txt  cycle i j0 mask(hex) data(hex)
// =============================================================================

  localparam int DMAX = 32;           // max M, N, K
  localparam int MAXJ = 100;          // max jobs per TC

  // ---------------------------------------------------------------------------
  // 1. Job table (jobs.txt)
  // ---------------------------------------------------------------------------
  sa_job_t jobs [MAXJ];
  int      n_jobs = 0;

  // ---------------------------------------------------------------------------
  // 2. Current job: operands (read by the SRAM BFM) and expected row stream
  // ---------------------------------------------------------------------------
  logic [255:0] a_mem [DMAX];
  logic [255:0] b_mem [DMAX];
  sa_seg_t      exp_q[$];
  int           cur_job = -1;
  int           M = 0, N = 0, K = 0;  // dims of the current job
  int           I = 8, TN = 1, NT = 1;

  // ---------------------------------------------------------------------------
  // 3. Run state of the current job (driver sets, scoreboard updates)
  // ---------------------------------------------------------------------------
  bit  active     = 1'b0;             // expectations armed: started, not done/cleared/reset
  int  t0         = 0;                // absolute cycle of the accepted start
  int  exp_done   = -1;               // job cycle of o_pe_done
  int  done_seen  = 0;
  int  rows_seen  = 0;
  int  reads_seen = 0;
  int  spurious   = 0;                // i_pe_start while busy (AS-01 report expected)

  task automatic load_jobs();
    int    fd, rc, j;
    string line, path;
    sa_job_t jb;
    path = {tc_dir, "/jobs.txt"};
    fd = $fopen(path, "r");
    if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);
    while ($fgets(line, fd) != 0) begin
      if (line.len() == 0 || line[0] == "#" || line[0] == "\n") continue;
      rc = $sscanf(line, "%d %d %d %d %d %d %d %d", j, jb.m, jb.n, jb.k, jb.done, jb.rows, jb.gap, jb.clr);
      if (rc != 8 || j != n_jobs || j >= MAXJ ||
          jb.m < 1 || jb.m > DMAX || jb.n < 1 || jb.n > DMAX || jb.k < 1 || jb.k > DMAX)
        $fatal(1, "TEST FAILED: malformed jobs.txt line %0d", n_jobs + 1);
      jobs[j] = jb;
      n_jobs++;
    end
    $fclose(fd);
    if (n_jobs == 0) $fatal(1, "TEST FAILED: no jobs in %s", path);
  endtask

  // load operands and expected rows of job j; set the current-job dims
  task automatic load_job(input int j);
    int      fd, rc;
    string   line;
    sa_seg_t s;
    if (j < 0 || j >= n_jobs) $fatal(1, "TEST FAILED: job %0d not in jobs.txt", j);
    $readmemh($sformatf("%s/job%0d_a.hex", tc_dir, j), a_mem);
    $readmemh($sformatf("%s/job%0d_b.hex", tc_dir, j), b_mem);
    exp_q.delete();
    fd = $fopen($sformatf("%s/job%0d_exp.txt", tc_dir, j), "r");
    if (fd == 0) $fatal(1, "TEST FAILED: cannot open job%0d_exp.txt", j);
    while ($fgets(line, fd) != 0) begin
      rc = $sscanf(line, "%d %d %d %h %h", s.cyc, s.idx, s.col, s.mask, s.data);
      if (rc != 5) $fatal(1, "TEST FAILED: malformed job%0d_exp.txt", j);
      exp_q.push_back(s);
    end
    $fclose(fd);
    if (exp_q.size() != jobs[j].rows) $fatal(1, "TEST FAILED: job%0d row count mismatch", j);
    cur_job = j;
    M  = jobs[j].m;
    N  = jobs[j].n;
    K  = jobs[j].k;
    I  = (K > P) ? K : P;
    TN = (N + P - 1) / P;
    NT = ((M + P - 1) / P) * TN;
  endtask
