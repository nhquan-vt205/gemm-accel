// Mô hình lệnh theo thứ tự descriptor, không dùng trạng thái nội bộ để dự đoán.
int results[5], clears, triple, simultaneous_b;
int next_rd, next_cp, next_wr, loaded, computed, written, start_cycle;
int total_cycles, load_cycles, comp_cycles, store_cycles;
logic [1:0] phase;
logic active_task;
bit saw_read_error, saw_write_error, saw_joint_abort;
int store_done_cycle;
logic [31:0] error_addr;
logic [1:0] owned_a, owned_bias, owned_c;
int owned_b[2];
localparam int TASK_TIMEOUT = 60000;

// Kiểm tra độ trễ của FSM độc lập với thời gian đợi phản hồi AXI.
idle_clear: assert property (@(posedge clk) disable iff (!rst_n)
  soft_req && !active_task && !soft_busy |=> soft_clr);
drained_clear: assert property (@(posedge clk) disable iff (!rst_n)
  soft_busy && !soft_clr && !rd_busy && !wr_busy |=> soft_clr);

function automatic int stride(input logic [15:0] raw, input int minimum);
  return raw == 0 ? minimum : int'(raw);
endfunction

task automatic check_read;
  int m, cols, k, rows, words, step;
  logic [31:0] base;
  logic b;
  if (next_rd >= n || rd_dst != phase || ptr[5:0] != 0)
    $fatal(1,"TEST FAILED: unexpected read job=%0d dst=%0d expected=%0d",next_rd,rd_dst,phase);
  m = int'(d[next_rd][0][7:0]);
  cols = int'(d[next_rd][0][15:8]);
  k = int'(d[next_rd][0][23:16]);
  if (code == int'(ERR_CFG) && next_rd >= expected_count && phase != DST_DESC)
    $fatal(1,"TEST FAILED: LOAD after invalid descriptor");
  if (phase != DST_DESC && d[next_rd][6][1] && written != next_rd)
    $fatal(1,"TEST FAILED: WAIT_PREV");
  case (phase)
    DST_DESC: begin
      base = addr[next_rd]; b = 0; rows = 1; words = 16; step = 64;
      phase = d[next_rd][6][3] ? DST_BIAS : DST_A;
    end
    DST_BIAS: begin
      base = d[next_rd][8]; b = expected_bias[next_rd]; rows = 1; words = cols; step = 4*cols;
      if (owned_bias[b]) $fatal(1,"TEST FAILED: BIAS overwrite");
      owned_bias[b] = 1;
      phase = DST_A;
    end
    DST_A: begin
      base = d[next_rd][1]; b = next_rd[0]; rows = m; words = k/4;
      step = stride(d[next_rd][4][15:0],k);
      if (owned_a[b]) $fatal(1,"TEST FAILED: A overwrite");
      owned_a[b] = 1;
      if (d[next_rd][6][2]) begin
        owned_b[expected_b[next_rd]]++;
        phase = DST_DESC;
      end else phase = DST_B;
    end
    default: begin
      base = d[next_rd][2]; b = expected_b[next_rd]; rows = k; words = cols/4;
      step = stride(d[next_rd][4][31:16],cols);
      if (owned_b[b] != 0) $fatal(1,"TEST FAILED: B overwrite");
      owned_b[b]++;
      phase = DST_DESC;
    end
  endcase
  if ({rd_base, rd_bank, rd_rows, rd_rwords, rd_stride} !==
      {base, b, rows[5:0], words[5:0], step[15:0]})
    $fatal(1,"TEST FAILED: read parameters job=%0d dst=%0d",next_rd,rd_dst);
  $fdisplay(trace_fd,"R %0d %0d %0d %h %0d %0d %0d %0d",cycle,next_rd,rd_dst,rd_base,
            rd_rows,rd_rwords,rd_stride,rd_bank);
  if (phase == DST_DESC) next_rd++;
endtask

task automatic check_compute;
  if (next_cp >= loaded || owned_c[comp_bank_c] ||
      {comp_dim,comp_post_en,comp_relu_en,comp_qm0,comp_qshift} !==
      {d[next_cp][0],d[next_cp][6][3],d[next_cp][6][4],d[next_cp][9],d[next_cp][10][4:0]} ||
      {comp_bank_a,comp_bank_b,comp_bank_bias,comp_bank_c} !==
      {next_cp[0],expected_b[next_cp],expected_bias[next_cp],next_cp[0]})
    $fatal(1,"TEST FAILED: compute job=%0d loaded=%0d",next_cp,loaded);
  owned_c[comp_bank_c] = 1;
  $fdisplay(trace_fd,"P %0d %0d %0d %0d %0d %0d",cycle,next_cp,comp_bank_a,comp_bank_b,
            comp_bank_bias,comp_bank_c);
  next_cp++;
endtask

task automatic check_write;
  int cols, step, words;
  logic post;
  if (next_wr >= n) $fatal(1,"TEST FAILED: unexpected extra store");
  cols = int'(d[next_wr][0][15:8]);
  post = d[next_wr][6][3];
  step = stride(d[next_wr][5][15:0], post ? cols : 4*cols);
  words = post ? cols/4 : cols;
  if (next_wr >= computed || next_wr >= expected_count + int'(code == 3) ||
      {wr_base,wr_bank,wr_rows,wr_rwords,wr_stride,wr_fmt} !==
      {d[next_wr][3],next_wr[0],d[next_wr][0][5:0],words[5:0],step[15:0],post})
    $fatal(1,"TEST FAILED: store job=%0d",next_wr);
  $fdisplay(trace_fd,"W %0d %0d %h %0d %0d %0d %0d %0d",cycle,next_wr,wr_base,
            wr_rows,wr_rwords,wr_stride,wr_bank,wr_fmt);
  next_wr++;
endtask

always @(posedge clk) begin
  cycle++;
  if (start_pulse) begin
    if (active_task) $fatal(1,"TEST FAILED: duplicate START");
    start_cycle = cycle;
    saw_read_error = 0;
    saw_write_error = 0;
    saw_joint_abort = 0;
    store_done_cycle = -1;
    active_task = 1;
    next_rd = 0; next_cp = 0; next_wr = 0;
    loaded = 0; computed = 0; written = 0;
    total_cycles = 0; load_cycles = 0; comp_cycles = 0; store_cycles = 0;
    phase = DST_DESC;
    owned_a = 0; owned_bias = 0; owned_c = 0;
    owned_b[0] = 0; owned_b[1] = 0;
    $fdisplay(trace_fd,"T %0d %0d",cycle,task_num);
  end
  if (active_task) begin
    if (cycle - start_cycle > TASK_TIMEOUT) $fatal(1,"TEST FAILED: timeout task=%0d",task_num);
    if (!start_pulse && desc_done_cnt !== written)
      $fatal(1,"TEST FAILED: DESC_DONE_CNT expected %0d got %0d",written,desc_done_cnt);
    total_cycles++;
    if (perf_load) load_cycles++;
    if (perf_comp) comp_cycles++;
    if (perf_store) store_cycles++;
    if (perf_load && perf_comp && perf_store) triple++;
    if (dut.reuse_b && pe_done && dut.bank == comp_bank_b) simultaneous_b++;
    if (perf_load != ((rd_start && rd_dst != DST_DESC) || (rd_busy && !fetching)) ||
        perf_comp != (pe_busy || pe_start) || perf_store != (wr_busy || wr_start))
      $fatal(1,"TEST FAILED: PERF phase mismatch");
    if (rd_abort != (soft_busy && rd_busy) || wr_abort != (soft_busy && wr_busy))
      $fatal(1,"TEST FAILED: DMA abort");
    if (rd_error) saw_read_error = 1;
    if (wr_error) saw_write_error = 1;
    if (rd_abort && wr_abort) saw_joint_abort = 1;
    if (hold_write == -1 && rd_error != wr_error) $fatal(1,"TEST FAILED: expected simultaneous errors");
    if (hold_write == -2 && (pe_start && next_cp != 0 || wr_error && !dut.want_c))
      $fatal(1,"TEST FAILED: COMPUTE grant on write error");
    if (soft_at == 6 && soft_req && !wr_done) $fatal(1,"TEST FAILED: reset must coincide with wr_done");
    // Yêu cầu reset phải đến khi pha mà kịch bản nhắm tới vẫn đang chạy.
    if (soft_req && (soft_at == 2 && !(rd_busy && fetching) ||
                     soft_at == 3 && !(rd_busy && !fetching) ||
                     soft_at == 4 && !pe_busy || soft_at == 5 && !wr_busy))
      $fatal(1,"TEST FAILED: soft reset missed target phase %0d",soft_at);
    if (rd_start) check_read();
    if (pe_start) check_compute();
    if (wr_start) check_write();
    if (rd_done && phase == DST_DESC && !rd_abort) loaded++;
    if (pe_done) begin
      computed++;
      owned_a[comp_bank_a] = 0;
      owned_b[comp_bank_b]--;
      if (comp_post_en) owned_bias[comp_bank_bias] = 0;
      $fdisplay(trace_fd,"C %0d",cycle);
    end
    if (wr_done && !wr_abort && !soft_req) begin
      store_done_cycle = cycle;
      written++;
      owned_c[wr_bank] = 0;
      $fdisplay(trace_fd,"S %0d",cycle);
    end
    if (rd_error || wr_error) $fdisplay(trace_fd,"E %0d %b %b",cycle,rd_error,wr_error);
  end else if (rd_start || pe_start || wr_start) $fatal(1,"TEST FAILED: stale command");
  if (done_pulse || err_pulse) begin
    if (done_pulse && cycle != store_done_cycle + 1)
      $fatal(1,"TEST FAILED: DONE must follow final STORE by one cycle");
    if (fail_write >= 0 && !saw_write_error) $fatal(1,"TEST FAILED: missing write fault");
    // DMA RTL có thể dừng trước FETCH bị lỗi nếu STORE lỗi trước.
    if (fail_read >= 0 && fail_write < 0 && !saw_read_error)
      $fatal(1,"TEST FAILED: missing read fault");
`ifndef FSM_DMA
    if (fail_read >= 0 && fail_write >= 0 && !saw_read_error)
      $fatal(1,"TEST FAILED: missing competing read fault");
`endif
    if (!active_task || soft_at != 0 || err_pulse != (code != 0) ||
        err_code !== code[3:0] || desc_done_cnt != expected_count ||
        err_desc_addr !== error_addr || written != expected_count ||
        (ptr[5:0] != 0 && cycle - start_cycle != 2) || rd_busy || wr_busy || pe_busy)
      $fatal(1,"TEST FAILED: task=%0d code=%0d count=%0d addr=%h",task_num,err_code,desc_done_cnt,err_desc_addr);
    results[code]++;
    active_task = 0;
    $fdisplay(trace_fd,"F %0d %0d %0d %h",cycle,code,written,err_desc_addr);
  end
  if (soft_clr) begin
    if (rd_busy || wr_busy) $fatal(1,"TEST FAILED: clear before DMA idle");
    if (soft_at == 7 && !saw_joint_abort)
      $fatal(1,"TEST FAILED: expected both DMA aborts");
    if (fail_write >= 0 && !saw_write_error)
      $fatal(1,"TEST FAILED: missing write fault during soft reset");
    if (soft_at == 0) $fatal(1,"TEST FAILED: unexpected clear");
    clears++;
    active_task = 0;
    $fdisplay(trace_fd,"X %0d",cycle);
  end
end
