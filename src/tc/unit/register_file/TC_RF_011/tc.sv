// TC_RF_011: PERF bão hòa ở 0xFFFF_FFFF (nạp giá trị gần đầy bằng ép tín hiệu trong mô phỏng), giữ nguyên sau
// khi xong và về 0 khi START mới.
task automatic run_tc();
  string a;
  a = "perf_sat";

  start_job(32'h0000_B000);
  perf_preload(32'hFFFF_FFFD, 32'hFFFF_FFFF, 32'hFFFF_FFFE, 32'h0000_0000);
  set_perf(1, 1, 1);
  repeat (5) tick();
  set_perf(0, 0, 0);
  pulse_done();

  rd_is(a, R_PERF_TOT, 32'hFFFF_FFFF);   // 0xFFFF_FFFD + 6 chu kỳ -> bão hòa, không quay về 0
  rd_is(a, R_PERF_LD,  32'hFFFF_FFFF);   // đã đầy từ đầu, các chu kỳ LOAD không làm tràn
  rd_is(a, R_PERF_CMP, 32'hFFFF_FFFF);
  rd_is(a, R_PERF_ST,  32'd5);            // STORE đếm bình thường 5 chu kỳ

  // sau khi xong vẫn giữ
  repeat (5) tick();
  rd_is("hold", R_PERF_TOT, 32'hFFFF_FFFF);
  rd_is("hold", R_PERF_ST,  32'd5);

  // START mới xóa về 0
  wr32(R_CTRL, 32'h0000_0004);
  rd_is("start_clears", R_PERF_LD,  32'd0);
  rd_is("start_clears", R_PERF_CMP, 32'd0);
  rd_is("start_clears", R_PERF_ST,  32'd0);
  pulse_done();
endtask
