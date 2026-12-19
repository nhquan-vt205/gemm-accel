// TC_RF_007: DONE. i_done_pulse đặt DONE và xóa BUSY; sticky đến lần START kế; DESC_DONE_CNT đọc thẳng từ cổng vào;
// PERF giữ giá trị sau khi tác vụ kết thúc và không đếm khi rảnh.
task automatic run_tc();
  string a;
  a = "done";

  start_job(32'h0000_6000);
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));
  repeat (5) tick();

  i_desc_done_cnt = 32'h0000_0003;
  pulse_done();
  rd_is(a, R_STATUS,   st(1, 0, 0, 4'd0));
  repeat (5) tick();
  rd_is("sticky", R_STATUS,   st(1, 0, 0, 4'd0));
  rd_is("done_cnt", R_DONE_CNT, 32'h0000_0003);
  rd_is("err_addr", R_ERR_ADDR, 32'h0000_0000);

  // PERF giữ giá trị sau khi xong, kể cả khi các tín hiệu pha vẫn nhảy lúc rảnh
  rd_is("perf_hold", R_PERF_TOT, m_total);
  set_perf(1, 1, 1);
  repeat (5) tick();
  set_perf(0, 0, 0);
  rd_is("perf_hold", R_PERF_TOT, m_total);
  rd_is("perf_hold", R_PERF_LD,  32'h0000_0000);

  // START mới xóa DONE
  i_desc_done_cnt = 32'h0000_0000;
  wr32(R_CTRL, 32'h0000_0004);
  rd_is("start_clears_done", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
  rd_is("done2", R_STATUS, st(1, 0, 0, 4'd0));
endtask
