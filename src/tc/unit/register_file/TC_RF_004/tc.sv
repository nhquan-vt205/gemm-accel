// TC_RF_004: START khi rảnh. Chụp DESC_PTR, o_start_pulse (1 chu kỳ) và BUSY xuất hiện cùng chu kỳ bvalid lên 1
// (spec Timing); đổi DESC_PTR khi bận không đổi o_cfg_desc_ptr; lần START sau lấy DESC_PTR mới.
task automatic run_tc();
  string a;
  a = "start_idle";

  wr32(R_DESC_PTR, 32'h0000_2000);
  sb_expect_write(R_CTRL, 32'h0000_0004, 4'hF);
  send_aw_w(R_CTRL, 32'h0000_0004, 4'hF);
  // chu kỳ wr_fire: chưa có B, chưa có xung start
  check_eq32(0, {31'd0, s_axi_bvalid}, a, "wr_fire cycle", "bvalid");
  check_eq32(0, {31'd0, o_start_pulse}, a, "wr_fire cycle", "o_start_pulse");
  tick();
  // chu kỳ kế: B, xung start và bản chụp cùng xuất hiện
  check_eq32(1, {31'd0, s_axi_bvalid}, a, "cycle after wr_fire", "bvalid");
  check_eq32(1, {31'd0, o_start_pulse}, a, "cycle after wr_fire", "o_start_pulse");
  check_eq32(32'h0000_2000, o_cfg_desc_ptr, a, "cycle after wr_fire", "o_cfg_desc_ptr");
  check_eq32(0, {31'd0, o_soft_req}, a, "cycle after wr_fire", "o_soft_req");
  recv_b(0, 1);
  chk_bresp(a);
  check_eq32(0, {31'd0, o_start_pulse}, a, "after B", "o_start_pulse");
  check_eq_int(1, n_start, a, "after B", "start count");

  // đọc STATUS sau B thấy tác vụ mới
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));
  rd_is(a, R_CTRL,   32'h0000_0000);

  // ghi DESC_PTR khi bận: lưu nhưng không đổi bản chụp
  wr32(R_DESC_PTR, 32'h0000_3000);
  check_eq32(32'h0000_2000, o_cfg_desc_ptr, "busy_write", "", "o_cfg_desc_ptr");
  rd_is("busy_write", R_DESC_PTR, 32'h0000_3000);

  // xong rồi START lần hai: lấy DESC_PTR mới
  pulse_done();
  rd_is("done", R_STATUS, st(1, 0, 0, 4'd0));
  wr32(R_CTRL, 32'h0000_0004);
  check_eq32(32'h0000_3000, o_cfg_desc_ptr, "start2", "", "o_cfg_desc_ptr");
  check_eq_int(2, n_start, "start2", "", "start count");
  rd_is("start2", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
endtask
