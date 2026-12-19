// TC_RF_006: giải mã CTRL. SOFT_RESET (bit 1) phát o_soft_req, thắng START trong cùng lệnh ghi; chỉ có hiệu lực
// khi wstrb[0] = 1; bit [31:3] và bit 0 dự trữ không có tác dụng; SOFT_RESET được nhận cả khi đang bận;
// DESC_PTR và o_cfg_desc_ptr giữ nguyên qua soft reset.
task automatic run_tc();
  string a;

  // 1. SOFT_RESET khi rảnh: o_soft_req cùng chu kỳ bvalid lên 1
  a = "soft_idle";
  sb_expect_write(R_CTRL, 32'h0000_0002, 4'hF);
  send_aw_w(R_CTRL, 32'h0000_0002, 4'hF);
  check_eq32(0, {31'd0, o_soft_req}, a, "wr_fire cycle", "o_soft_req");
  tick();
  check_eq32(1, {31'd0, s_axi_bvalid}, a, "cycle after wr_fire", "bvalid");
  check_eq32(1, {31'd0, o_soft_req}, a, "cycle after wr_fire", "o_soft_req");
  check_eq32(0, {31'd0, o_start_pulse}, a, "cycle after wr_fire", "o_start_pulse");
  recv_b(0, 1);
  check_eq32(0, {31'd0, o_soft_req}, a, "after B", "o_soft_req");
  check_eq_int(1, n_soft, a, "after B", "soft count");
  check_eq_int(0, n_start, a, "after B", "start count");
  rd_is(a, R_STATUS, 32'h0000_0000);

  // 2. START và SOFT_RESET trong cùng lệnh ghi: chỉ có o_soft_req
  a = "start_and_soft";
  wr32(R_CTRL, 32'h0000_0006);
  repeat (3) tick();
  check_eq_int(2, n_soft, a, "CTRL=0x6", "soft count");
  check_eq_int(0, n_start, a, "CTRL=0x6", "start count");
  rd_is(a, R_STATUS, 32'h0000_0000);

  // 3. wstrb[0] = 0: lệnh không có hiệu lực
  a = "strb0_zero";
  wr32(R_CTRL, 32'h0000_0004, 4'b1110);
  wr32(R_CTRL, 32'h0000_0002, 4'b1110);
  wr32(R_CTRL, 32'h0000_0006, 4'b0000);
  repeat (3) tick();
  check_eq_int(2, n_soft, a, "wstrb[0]=0", "soft count");
  check_eq_int(0, n_start, a, "wstrb[0]=0", "start count");

  // 4. Chỉ bit dự trữ: không có tác dụng
  a = "reserved_bits";
  wr32(R_CTRL, 32'hFFFF_FFF9);
  repeat (3) tick();
  check_eq_int(2, n_soft, a, "CTRL=0xFFFFFFF9", "soft count");
  check_eq_int(0, n_start, a, "CTRL=0xFFFFFFF9", "start count");
  rd_is(a, R_STATUS, 32'h0000_0000);

  // 5. wstrb = 0001 vẫn đủ để START có hiệu lực
  a = "strb0_only";
  wr32(R_DESC_PTR, 32'h0000_7000);
  wr32(R_CTRL, 32'hFFFF_FF04, 4'b0001);
  check_eq_int(1, n_start, a, "wstrb=0001", "start count");
  check_eq32(32'h0000_7000, o_cfg_desc_ptr, a, "wstrb=0001", "o_cfg_desc_ptr");
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));
  rd_is(a, R_CTRL,   32'h0000_0000);

  // 6. SOFT_RESET khi đang bận: chỉ phát o_soft_req; FSM giả thực hiện soft reset
  a = "soft_busy_job";
  wr32(R_CTRL, 32'h0000_0002);
  check_eq_int(3, n_soft, a, "SOFT_RESET while busy", "soft count");
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));          // chưa đổi cho đến khi FSM xử lý
  set_soft_busy(1);
  rd_is(a, R_STATUS, 32'h0000_0002);               // đang soft reset: chỉ BUSY
  pulse_soft_clr();
  set_soft_busy(0);
  rd_is(a, R_STATUS,   32'h0000_0000);             // soft clear: STATUS về 0
  rd_is(a, R_DESC_PTR, 32'h0000_7000);             // DESC_PTR giữ nguyên
  check_eq32(32'h0000_7000, o_cfg_desc_ptr, a, "after soft clear", "o_cfg_desc_ptr");
endtask
