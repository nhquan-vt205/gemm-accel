// TC_RF_001: giá trị sau reset của mọi thanh ghi; reset bất đồng bộ giữa lúc đang bận; reset khi B đang treo
// hoặc R đang treo, và khi mới nhận một trong hai kênh AW/W.
task automatic run_tc();
  string a;

  // 1. Giá trị sau reset
  a = "after_reset";
  rd_is(a, R_STATUS,   32'h0000_0000);
  rd_is(a, R_CTRL,     32'h0000_0000);
  rd_is(a, R_HW_CFG,   HW_CONFIG);
  rd_is(a, R_PERF_TOT, 32'h0000_0000);
  rd_is(a, R_PERF_LD,  32'h0000_0000);
  rd_is(a, R_PERF_CMP, 32'h0000_0000);
  rd_is(a, R_PERF_ST,  32'h0000_0000);
  rd_is(a, R_DESC_PTR, 32'h0000_0000);
  rd_is(a, R_ERR_ADDR, 32'h0000_0000);
  rd_is(a, R_DONE_CNT, 32'h0000_0000);
  check_eq32(0, {31'd0, o_start_pulse}, a, "rst_n=1", "o_start_pulse");
  check_eq32(0, {31'd0, o_soft_req}, a, "rst_n=1", "o_soft_req");
  check_eq32(0, o_cfg_desc_ptr, a, "rst_n=1", "o_cfg_desc_ptr");
  check_eq32(1, {31'd0, s_axi_awready}, a, "rst_n=1", "awready");
  check_eq32(1, {31'd0, s_axi_wready}, a, "rst_n=1", "wready");
  check_eq32(1, {31'd0, s_axi_arready}, a, "rst_n=1", "arready");

  // 2. Đang bận, DESC_PTR và PERF khác 0, rồi reset bất đồng bộ giữa hai cạnh clock
  set_perf(1, 1, 1);
  start_job(32'h0000_1000);
  repeat (3) tick();
  rd_is("busy_before_reset", R_DESC_PTR, 32'h0000_1000);
  check_eq32(32'h0000_1000, o_cfg_desc_ptr, "busy_before_reset", "", "o_cfg_desc_ptr");

  a = "async_reset";
  assert_reset();
  check_eq32(0, o_cfg_desc_ptr, a, "rst_n=0, before any posedge", "o_cfg_desc_ptr");
  check_eq32(0, {31'd0, o_start_pulse}, a, "rst_n=0, before any posedge", "o_start_pulse");
  check_eq32(0, {31'd0, o_soft_req}, a, "rst_n=0, before any posedge", "o_soft_req");
  tick();
  tick();
  set_perf(0, 0, 0);
  release_reset();
  a = "after_reset2";
  rd_is(a, R_STATUS,   32'h0000_0000);
  rd_is(a, R_DESC_PTR, 32'h0000_0000);
  rd_is(a, R_PERF_TOT, 32'h0000_0000);
  rd_is(a, R_PERF_LD,  32'h0000_0000);
  rd_is(a, R_PERF_CMP, 32'h0000_0000);
  rd_is(a, R_PERF_ST,  32'h0000_0000);
  check_eq32(0, o_cfg_desc_ptr, a, "rst_n=1", "o_cfg_desc_ptr");

  // 3. B đang treo (bready = 0) rồi reset: bvalid về 0 ngay, DESC_PTR về 0
  sb_expect_write(R_DESC_PTR, 32'h0000_1234, 4'hF);
  send_aw_w(R_DESC_PTR, 32'h0000_1234, 4'hF);
  while (!s_axi_bvalid) tick();
  check_eq32(1, {31'd0, s_axi_bvalid}, "b_pending", "bready=0", "bvalid");
  assert_reset();
  check_eq32(0, {31'd0, s_axi_bvalid}, a, "rst_n=0, B pending", "bvalid");
  check_eq32(1, {31'd0, s_axi_awready}, a, "rst_n=0, B pending", "awready");
  tick();
  release_reset();
  rd_is("b_pending_reset", R_DESC_PTR, 32'h0000_0000);

  // 4. AW đã nhận mà chưa có W, rồi reset: cờ AW phải bị xóa
  send_aw(R_DESC_PTR, 0);
  check_eq32(0, {31'd0, s_axi_awready}, "aw_pending", "AW accepted, no W yet", "awready");
  assert_reset();
  check_eq32(1, {31'd0, s_axi_awready}, a, "rst_n=0, AW held", "awready");
  tick();
  release_reset();
  send_w(32'hCAFE_F00D, 4'hF, 0);
  repeat (4) begin
    tick();
    check_eq32(0, {31'd0, dut.wr_fire}, "w_only", "only W after reset", "wr_fire");
  end
  sb_expect_write(R_DESC_PTR, 32'hCAFE_F00D, 4'hF);
  axil_push_aw(R_DESC_PTR, 0);
  axil_push_b(0, 1'b1);
  axil_wait_all();
  chk_bresp("write_after_reset");
  rd_is("readback", R_DESC_PTR, 32'hCAFE_F00D);
  // Không ghép AW bị reset với W của lệnh tiếp theo.
  check_eq_int(0, u_sva.cov_aw_first, "reset", "coverage", "AW first");
  check_eq_int(1, u_sva.cov_w_first,  "reset", "coverage", "W first");

  // 5. Reset hủy cả W lẻ và R đang treo. AW sau reset phải chờ dữ liệu mới.
  start_job(32'h0000_1400);
  send_w(32'hDEAD_BEEF, 4'hF, 0);
  send_ar(R_PERF_TOT, 0);
  check_eq32(1, {31'd0, s_axi_rvalid}, "pending", "", "rvalid");
  check_eq32(0, {31'd0, s_axi_wready}, "pending", "", "wready");
  assert_reset();
  check_eq32(0, {31'd0, s_axi_rvalid}, "async_reset", "", "rvalid");
  check_eq32(0, s_axi_rdata, "async_reset", "", "rdata");
  check_eq32(1, {31'd0, s_axi_wready}, "async_reset", "", "wready");
  tick();
  release_reset();
  send_aw(R_DESC_PTR, 0);
  repeat (3) tick();
  check_eq32(0, {31'd0, s_axi_bvalid}, "aw_only", "", "bvalid");
  sb_expect_write(R_DESC_PTR, 32'h1234_5678, 4'hF);
  axil_push_w(32'h1234_5678, 4'hF, 0);
  axil_push_b(0, 1'b1);
  axil_wait_all();
  chk_bresp("new_w");
  rd_is("new_w", R_DESC_PTR, 32'h1234_5678);
  rd_is("reset_perf", R_PERF_TOT, 0);
  check_eq_int(1, u_sva.cov_w_first, "reset", "coverage", "W first");
  check_eq_int(1, u_sva.cov_aw_first, "reset", "coverage", "AW first");
endtask
