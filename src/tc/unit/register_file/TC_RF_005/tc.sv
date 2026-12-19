// TC_RF_005: START khi bận bị bỏ qua (không lỗi, không xung, không đổi gì); START khi i_soft_busy = 1 bị bỏ qua;
// ghi DESC_PTR khi bận được lưu nhưng chỉ có hiệu lực ở lần START kế tiếp.
task automatic run_tc();
  string a;
  a = "start_busy";

  start_job(32'h0000_4000);
  check_eq_int(1, n_start, a, "after first START", "start count");

  // START lần hai khi đang bận
  wr32(R_CTRL, 32'h0000_0004);
  repeat (3) tick();
  check_eq_int(1, n_start, a, "START while busy", "start count");
  check_eq32(32'h0000_4000, o_cfg_desc_ptr, a, "START while busy", "o_cfg_desc_ptr");
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));

  // ghi DESC_PTR khi bận
  wr32(R_DESC_PTR, 32'h0000_5000);
  rd_is(a, R_DESC_PTR, 32'h0000_5000);
  check_eq32(32'h0000_4000, o_cfg_desc_ptr, a, "DESC_PTR written while busy", "o_cfg_desc_ptr");

  pulse_done();
  rd_is("done", R_STATUS, st(1, 0, 0, 4'd0));

  // START trong lúc soft_busy = 1: bị bỏ qua, DONE cũ vẫn còn sau khi soft_busy hạ
  a = "start_soft_busy";
  set_soft_busy(1);
  wr32(R_CTRL, 32'h0000_0004);
  repeat (3) tick();
  check_eq_int(1, n_start, a, "i_soft_busy=1", "start count");
  rd_is(a, R_STATUS, 32'h0000_0002);
  set_soft_busy(0);
  rd_is(a, R_STATUS, st(1, 0, 0, 4'd0));
  check_eq_int(1, n_start, a, "i_soft_busy=0", "start count");

  // START bình thường sau đó lấy DESC_PTR mới
  wr32(R_CTRL, 32'h0000_0004);
  check_eq_int(2, n_start, "start2", "", "start count");
  check_eq32(32'h0000_5000, o_cfg_desc_ptr, "start2", "", "o_cfg_desc_ptr");
  rd_is("start2", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
endtask
