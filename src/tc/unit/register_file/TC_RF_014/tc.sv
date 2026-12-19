// TC_RF_014: B backpressure. bvalid giữ khi bready = 0; AW/W thứ hai bị chặn (awready = wready = 0) cho đến khi
// B thứ nhất được nhận; lệnh thứ hai không mất (đọc lại DESC_PTR thấy giá trị của lệnh thứ hai).
task automatic run_tc();
  string a;
  a = "b_stall";

  sb_expect_write(R_DESC_PTR, 32'hAAAA_0001, 4'hF);
  sb_expect_write(R_DESC_PTR, 32'hBBBB_0002, 4'hF);

  // lệnh 1
  send_aw_w(R_DESC_PTR, 32'hAAAA_0001, 4'hF);

  // lệnh 2 đã valid khi B của lệnh 1 còn treo (bready = 0 thêm 5 chu kỳ); kiểm trong lúc B treo
  axil_push_b(5, 1'b0);
  axil_push_aw(R_DESC_PTR, 1);
  axil_push_w(32'hBBBB_0002, 4'hF, 1);
  while (!s_axi_bvalid) tick();
  repeat (4) begin
    tick();
    check_eq32(1, {31'd0, s_axi_bvalid}, a, "bready=0", "bvalid");
    check_eq32(0, {31'd0, s_axi_awready}, a, "bready=0", "awready");
    check_eq32(0, {31'd0, s_axi_wready}, a, "bready=0", "wready");
    check_eq32(0, {30'd0, s_axi_bresp}, a, "bready=0", "bresp");
  end
  axil_wait_all();
  chk_bresp("first_b");

  // lệnh 2 được nhận ngay chu kỳ sau bắt tay B của lệnh 1
  check_eq_int(1, aw_hs_cyc - b_hs_cyc, "second_aw", "", "aw_hs - b_hs (cycles)");
  check_eq_int(1, w_hs_cyc - b_hs_cyc, "second_w", "", "w_hs - b_hs (cycles)");

  // B của lệnh 2
  recv_b(0, 1);
  chk_bresp("second_b");
  rd_is("readback", R_DESC_PTR, 32'hBBBB_0002);
endtask
