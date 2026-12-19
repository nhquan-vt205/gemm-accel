// TC_RF_009: i_soft_busy và i_soft_clr. soft_busy = 1 thì STATUS đọc 0x2 (chỉ BUSY) mà không đổi cờ bên trong;
// soft_clr xóa BUSY/DONE/ERROR/ERR_CODE/PERF, giữ DESC_PTR và o_cfg_desc_ptr;
// ưu tiên soft_clr > chấp nhận START > done/err.
task automatic run_tc();
  string a;

  // 1. soft_busy chỉ che STATUS khi đọc
  a = "soft_busy";
  start_job(32'h0000_9000);
  pulse_done();
  rd_is(a, R_STATUS, st(1, 0, 0, 4'd0));
  set_soft_busy(1);
  rd_is(a, R_STATUS, 32'h0000_0002);
  set_soft_busy(0);
  rd_is(a, R_STATUS, st(1, 0, 0, 4'd0));

  // 2. soft_clr khi DONE: STATUS 0, DESC_PTR và bản chụp giữ nguyên
  a = "soft_clr_done";
  pulse_soft_clr();
  rd_is(a, R_STATUS,   32'h0000_0000);
  rd_is(a, R_DESC_PTR, 32'h0000_9000);
  check_eq32(32'h0000_9000, o_cfg_desc_ptr, a, "", "o_cfg_desc_ptr");

  // 3. soft_clr khi bận: xóa BUSY và PERF
  a = "soft_clr_busy";
  set_perf(1, 1, 1);
  start_job(32'h0000_9100);
  repeat (4) tick();
  pulse_soft_clr();
  set_perf(0, 0, 0);
  rd_is(a, R_STATUS,   32'h0000_0000);
  rd_is(a, R_PERF_TOT, 32'h0000_0000);
  rd_is(a, R_PERF_LD,  32'h0000_0000);
  rd_is(a, R_PERF_CMP, 32'h0000_0000);
  rd_is(a, R_PERF_ST,  32'h0000_0000);
  rd_is(a, R_DESC_PTR, 32'h0000_9100);
  check_eq32(32'h0000_9100, o_cfg_desc_ptr, a, "", "o_cfg_desc_ptr");

  // 4. soft_clr và i_done_pulse cùng chu kỳ: soft_clr thắng, không có DONE
  a = "soft_clr_vs_done";
  start_job(32'h0000_9200);
  i_soft_clr   = 1'b1;
  i_done_pulse = 1'b1;
  tick();
  i_soft_clr   = 1'b0;
  i_done_pulse = 1'b0;
  rd_is(a, R_STATUS, 32'h0000_0000);

  // 5. soft_clr cùng chu kỳ wr_fire của START: soft_clr thắng, lệnh không được chấp nhận (B vẫn trả OKAY)
  a = "soft_clr_vs_start";
  begin
    int n0;
    n0 = n_start;
    wr32(R_DESC_PTR, 32'h0000_9300);
    sb_expect_write(R_CTRL, 32'h0000_0004, 4'hF);
    send_aw_w(R_CTRL, 32'h0000_0004, 4'hF);
    i_soft_clr = 1'b1;       // có hiệu lực ở cạnh clock của wr_fire
    tick();
    i_soft_clr = 1'b0;
    recv_b(0, 1);
    chk_bresp(a);
    repeat (2) tick();
    check_eq_int(n0, n_start, a, "soft_clr = wr_fire", "start count");
    check_eq32(32'h0000_9200, o_cfg_desc_ptr, a, "soft_clr = wr_fire", "o_cfg_desc_ptr");
    rd_is(a, R_STATUS, 32'h0000_0000);
  end

  // 6. Sau soft clear, START hoạt động bình thường
  a = "start_after_clr";
  wr32(R_CTRL, 32'h0000_0004);
  check_eq32(32'h0000_9300, o_cfg_desc_ptr, a, "", "o_cfg_desc_ptr");
  rd_is(a, R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
  rd_is(a, R_STATUS, st(1, 0, 0, 4'd0));
endtask
