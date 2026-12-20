// Một dòng điều khiển cho mỗi tác vụ, sau đó là n descriptor (địa chỉ và 16 word).
task automatic run_tc;
  int fd, fields, prev_clears, prev_reuse;
  logic b, bias;
  fd = $fopen(stim_path,"r");
  if (fd == 0) $fatal(1,"TEST FAILED: cannot open %s",stim_path);
  while (!$feof(fd)) begin
    fields = $fscanf(fd,"%d %d %d %d %d %d %d %h",n,expected_count,code,fail_read,fail_write,soft_at,hold_write,ptr);
    if (fields <= 0 && $feof(fd)) break;
    if (fields != 8 || n < 1 || n > 7 || code < 0 || code > 4 ||
        expected_count < 0 || expected_count > n || (code != 0 && expected_count == n))
      $fatal(1,"TEST FAILED: malformed task header");
`ifdef FSM_DMA
    if (soft_at >= 6 || hold_write < 0)
      $fatal(1,"TEST FAILED: precise edge injection requires the DMA responder");
`endif
    b = 0; bias = 0;
    for (int i=0; i<n; i++) begin
      if ($fscanf(fd,"%h",addr[i]) != 1) $fatal(1,"TEST FAILED: missing descriptor address");
      for (int w=0; w<16; w++)
        if ($fscanf(fd,"%h",d[i][w]) != 1) $fatal(1,"TEST FAILED: missing descriptor word");
      if (!d[i][6][2] && i > 0) b = !b;
      expected_b[i] = b;
      expected_bias[i] = d[i][6][3] && bias;
      if (d[i][6][3]) bias = !bias;
    end
    error_addr = code == 0 ? 0 : (ptr[5:0] != 0 ? ptr : addr[expected_count]);
    task_num++;
    prev_clears = clears;
    prev_reuse = simultaneous_b;
    write_reg(REG_DESC_PTR,ptr);
    if (soft_at != 1) begin
      write_reg(REG_CTRL,4);
      if (!active_task) $fatal(1,"TEST FAILED: missing START");
    end
    if (soft_at != 0) begin
      case (soft_at)
        1: ; // idle
        2: while (!(rd_busy && fetching)) @(negedge clk);
        3: while (!(rd_busy && !fetching)) @(negedge clk);
        4: while (!pe_busy) @(negedge clk);
        5: while (!wr_busy) @(negedge clk);
        6: while (wr_left != 3) @(negedge clk);
        7: while (!(rd_left > 4 && wr_left > 4)) @(negedge clk);
        default: $fatal(1,"TEST FAILED: soft reset selector");
      endcase
      write_reg(REG_CTRL,2);
      if (!soft_busy) $fatal(1,"TEST FAILED: missing soft_busy");
      // DMA phải hoàn tất burst đã nhận. Giới hạn cả khi reset từ IDLE.
      repeat (TASK_TIMEOUT) begin
        if (!soft_busy) break;
        @(negedge clk);
      end
      if (soft_busy) $fatal(1,"TEST FAILED: soft reset timeout");
      if (clears != prev_clears + 1) $fatal(1,"TEST FAILED: clear count");
      check_reg(REG_STATUS,0);
      check_reg(REG_DESC_PTR,ptr);
      check_reg(REG_DESC_DONE_CNT,0);
      check_reg(REG_ERR_DESC_ADDR,0);
      check_reg(REG_PERF_TOTAL,0);
      check_reg(REG_PERF_LOAD,0);
      check_reg(REG_PERF_COMPUTE,0);
      check_reg(REG_PERF_STORE,0);
    end else begin
      while (active_task) @(negedge clk);
      if (hold_write == -3 && simultaneous_b == prev_reuse)
        $fatal(1,"TEST FAILED: R_RB did not coincide with PE done");
      check_reg(REG_STATUS,code == 0 ? 1 : (code << 4) | 4);
      check_reg(REG_DESC_DONE_CNT,expected_count);
      check_reg(REG_ERR_DESC_ADDR,error_addr);
      check_reg(REG_PERF_TOTAL,total_cycles);
      check_reg(REG_PERF_LOAD,load_cycles);
      check_reg(REG_PERF_COMPUTE,comp_cycles);
      check_reg(REG_PERF_STORE,store_cycles);
    end
  end
  $fclose(fd);
  if ($test$plusargs("REQUIRE_OVERLAP") && triple == 0)
    $fatal(1,"TEST FAILED: no simultaneous LOAD, COMPUTE and STORE");
  if (task_num == 0) $fatal(1,"TEST FAILED: empty stimulus");
endtask
