// TC_RF_012: đọc và ghi cùng chu kỳ: bắt tay AR trùng cạnh clock của wr_fire -> đọc trả giá trị TRƯỚC lệnh ghi
// (spec mục 4). Áp dụng cho DESC_PTR và cho STATUS khi lệnh ghi là START.
task automatic run_tc();
  string a;

  // 1. DESC_PTR
  a = "rd_wr_same_cycle";
  wr32(R_DESC_PTR, 32'h1111_1111);
  sb_expect_write(R_DESC_PTR, 32'h2222_2222, 4'hF);
  send_aw_w(R_DESC_PTR, 32'h2222_2222, 4'hF);
  check_eq32(1, {31'd0, dut.wr_fire}, a, "AW/W just accepted", "wr_fire");
  axi_read(R_DESC_PTR, 0, 0, 1);                 // AR bắt tay ở cạnh clock của wr_fire
  check_eq32(32'h1111_1111, last_rdata, a, "AR on the wr_fire edge", "rdata");
  check_eq32(0, {30'd0, last_rresp}, a, "AR on the wr_fire edge", "rresp");
  recv_b(0, 1);
  chk_bresp(a);
  rd_is("after_write", R_DESC_PTR, 32'h2222_2222);

  // 2. STATUS cùng chu kỳ với START: đọc thấy trạng thái rảnh, lần đọc sau thấy BUSY
  a = "status_vs_start";
  sb_expect_write(R_CTRL, 32'h0000_0004, 4'hF);
  send_aw_w(R_CTRL, 32'h0000_0004, 4'hF);
  axi_read(R_STATUS, 0, 0, 1);
  check_eq32(st(0, 0, 0, 4'd0), last_rdata, a, "AR on the wr_fire edge of START", "rdata");
  recv_b(0, 1);
  chk_bresp(a);
  rd_is("after_start", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
endtask
