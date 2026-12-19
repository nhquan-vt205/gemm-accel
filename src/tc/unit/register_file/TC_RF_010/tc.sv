// TC_RF_010: bộ đếm PERF. Mỗi chu kỳ busy_flag = 1 (không tính chu kỳ chấp nhận): TOTAL++, và LOAD/COMPUTE/STORE++
// khi tín hiệu pha tương ứng bằng 1. Giữ giá trị sau khi xong, không đếm khi rảnh, xóa khi START mới.
// Giá trị mong đợi tự tính từ lịch tín hiệu pha (và đối chiếu với model suy từ port).
task automatic run_tc();
  string a;
  a = "perf";

  // lịch pha (mỗi dòng là số cạnh clock khi busy_flag = 1):
  //   1 cạnh đầu (cạnh nhận B, chưa có pha), 3 LOAD, 4 COMPUTE, 2 cả ba, 3 trống, 1 cạnh i_done_pulse
  start_job(32'h0000_A000);
  set_perf(1, 0, 0); repeat (3) tick();
  set_perf(0, 1, 0); repeat (4) tick();
  set_perf(1, 1, 1); repeat (2) tick();
  set_perf(0, 0, 0); repeat (3) tick();
  pulse_done();

  rd_is(a, R_PERF_TOT, 32'd14);
  rd_is(a, R_PERF_LD,  32'd5);
  rd_is(a, R_PERF_CMP, 32'd6);
  rd_is(a, R_PERF_ST,  32'd2);
  check_eq32(32'd14, m_total, a, "port-derived model", "m_total");
  check_eq32(32'd5, m_load, a, "port-derived model", "m_load");
  check_eq32(32'd6, m_comp, a, "port-derived model", "m_comp");
  check_eq32(32'd2, m_store, a, "port-derived model", "m_store");

  // giữ nguyên khi rảnh, kể cả khi tín hiệu pha vẫn nhảy
  set_perf(1, 1, 1);
  repeat (5) tick();
  set_perf(0, 0, 0);
  rd_is("hold", R_PERF_TOT, 32'd14);
  rd_is("hold", R_PERF_LD,  32'd5);
  rd_is("hold", R_PERF_CMP, 32'd6);
  rd_is("hold", R_PERF_ST,  32'd2);

  // START mới xóa về 0; không có pha thì LOAD/COMPUTE/STORE vẫn 0
  wr32(R_CTRL, 32'h0000_0004);
  rd_is("start_clears", R_PERF_LD,  32'd0);
  rd_is("start_clears", R_PERF_CMP, 32'd0);
  rd_is("start_clears", R_PERF_ST,  32'd0);
  pulse_done();

  // PERF khớp model sau một tác vụ có pha lệch ngẫu nhiên
  set_perf(1, 0, 1); repeat (7) tick();
  set_perf(0, 0, 0);
  wr32(R_CTRL, 32'h0000_0004);
  set_perf(0, 1, 1); repeat (5) tick();
  set_perf(1, 0, 0); repeat (6) tick();
  set_perf(0, 0, 0);
  pulse_done();
  rd_is("model", R_PERF_TOT, m_total);
  rd_is("model", R_PERF_LD,  m_load);
  rd_is("model", R_PERF_CMP, m_comp);
  rd_is("model", R_PERF_ST,  m_store);
endtask
