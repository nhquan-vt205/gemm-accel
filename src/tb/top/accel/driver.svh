// =============================================================================
// driver.svh — một tác vụ = ghi DESC_PTR, ghi START, đọc STATUS tới khi
// DONE hoặc ERROR, rồi đối chiếu STATUS, DESC_DONE_CNT, ERR_DESC_ADDR và lấy
// bốn bộ đếm PERF. Đúng trình tự firmware trong spec hệ thống mục 2.
// Dòng [PERF] của mỗi tác vụ là đầu vào cho src/sim/scripts/collect_top_perf.py.
// =============================================================================

localparam int TASK_TIMEOUT = 400000;   // chu kỳ, cho mỗi tác vụ

task automatic wait_result(output logic [31:0] status);
  int t0;
  t0 = cycle;
  forever begin
    read_reg(REG_STATUS, status);
    if (status[0] || status[2]) break;
    if (cycle - t0 > TASK_TIMEOUT) $fatal(1, "TEST FAILED: TIMEOUT waiting for DONE/ERROR");
    repeat (8) @(negedge clk);
  end
  if (status[1]) $fatal(1, "TEST FAILED: BUSY still set together with DONE/ERROR");
  if (status[31:8] != 0 || status[3] != 0)
    $fatal(1, "TEST FAILED: reserved STATUS bits %h", status);
endtask

task automatic wait_idle;
  int t0;
  logic [31:0] status;
  t0 = cycle;
  forever begin
    read_reg(REG_STATUS, status);
    if (!status[1]) break;
    if (cycle - t0 > TASK_TIMEOUT) $fatal(1, "TEST FAILED: TIMEOUT waiting for soft reset");
    repeat (4) @(negedge clk);
  end
endtask

task automatic check_quiet;
  repeat (32) begin
    @(negedge clk);
    if (m_axi_arvalid || m_axi_awvalid || m_axi_wvalid)
      $fatal(1, "TEST FAILED: AXI master still active after task end");
  end
endtask

task automatic run_task(input logic [31:0] ptr, input int cnt, input int code,
                        input logic [31:0] err_addr, input logic [31:0] rd_err,
                        input logic [31:0] wr_err, input logic [31:0] ign_a,
                        input int ign_n_bytes, input int soft_at);
  int jobs, b_start, b_rdb, b_wrb, b_rdbeat, b_wrbeat, b_ovl3, b_ovl2, b_pe, b_stall;
  longint macs;
  logic [31:0] status, total, c_load, c_comp, c_store;
  task_num++;
  rd_err_addr = (rd_err == 32'hffff_ffff) ? -1 : int'(rd_err);
  wr_err_addr = (wr_err == 32'hffff_ffff) ? -1 : int'(wr_err);
  if (ign_n_bytes > 0) add_ignore(ign_a, ign_n_bytes);
  jobs = chain_len(ptr);
  macs = chain_macs(ptr);
  b_rdb = rd_bursts; b_wrb = wr_bursts;
  b_rdbeat = rd_beats_tot; b_wrbeat = wr_beats_tot;
  b_ovl3 = ovl3; b_ovl2 = ovl2; b_pe = pe_cycles; b_stall = axi_stall_cycles;
  b_start = start_count;

  write_reg(REG_DESC_PTR, ptr);
  write_reg(REG_CTRL, 32'h4);
  if (start_count != b_start + 1) $fatal(1, "TEST FAILED: START was not accepted");

  if (soft_at > 0) begin
    repeat (soft_at) @(negedge clk);
    write_reg(REG_CTRL, 32'h2);
    wait_idle();
    // Soft reset không báo kết quả và xóa bộ đếm, nhưng giữ DESC_PTR (mục 4.5).
    check_reg(REG_STATUS, 32'h0);
    check_reg(REG_DESC_PTR, ptr);
    check_reg(REG_DESC_DONE_CNT, 32'h0);
    check_reg(REG_ERR_DESC_ADDR, 32'h0);
    check_reg(REG_PERF_TOTAL, 32'h0);
    check_reg(REG_PERF_LOAD, 32'h0);
    check_reg(REG_PERF_COMPUTE, 32'h0);
    check_reg(REG_PERF_STORE, 32'h0);
    check_quiet();
    $display("[SOFT] task=%0d jobs=%0d after=%0d cycles", task_num, jobs, soft_at);
  end else begin
    wait_result(status);
    if (status !== (code == 0 ? 32'h1 : ((32'(code) << 4) | 32'h4)))
      $fatal(1, "TEST FAILED: STATUS %h, expected code %0d", status, code);
    check_reg(REG_DESC_DONE_CNT, 32'(cnt));
    check_reg(REG_ERR_DESC_ADDR, err_addr);
    read_reg(REG_PERF_TOTAL, total);
    read_reg(REG_PERF_LOAD, c_load);
    read_reg(REG_PERF_COMPUTE, c_comp);
    read_reg(REG_PERF_STORE, c_store);
    if (total == 0) $fatal(1, "TEST FAILED: PERF_TOTAL zero");
    if (c_load > total || c_comp > total || c_store > total)
      $fatal(1, "TEST FAILED: PERF phase counter above PERF_TOTAL");
    if (meas_total != int'(total))
      $fatal(1, "TEST FAILED: PERF_TOTAL %0d, observed %0d busy cycles", total, meas_total);
    check_quiet();
    $display("[PERF] task=%0d ptr=%08x jobs=%0d macs=%0d code=%0d cnt=%0d total=%0d load=%0d comp=%0d store=%0d pe=%0d ovl3=%0d ovl2=%0d rd_bursts=%0d wr_bursts=%0d rd_beats=%0d wr_beats=%0d axi_stall=%0d",
             task_num, ptr, jobs, macs, code, cnt, total, c_load, c_comp, c_store,
             pe_cycles - b_pe, ovl3 - b_ovl3, ovl2 - b_ovl2, rd_bursts - b_rdb,
             wr_bursts - b_wrb, rd_beats_tot - b_rdbeat, wr_beats_tot - b_wrbeat,
             axi_stall_cycles - b_stall);
  end
  rd_err_addr = -1;
  wr_err_addr = -1;
endtask
