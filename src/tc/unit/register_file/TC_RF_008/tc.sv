// TC_RF_008: ERROR. i_err_pulse đặt ERROR và ERR_CODE (1..4), xóa BUSY; sticky đến lần START kế;
// ERR_DESC_ADDR và DESC_DONE_CNT đọc thẳng từ cổng vào; START mới xóa ERROR và ERR_CODE.
task automatic run_tc();
  string a;

  for (int code = 1; code <= 4; code++) begin
    a = $sformatf("error code=%0d", code);
    start_job(32'h0000_8000 + 32'(code * 64));
    repeat (2) tick();
    i_err_desc_addr = 32'hAB00_0000 + 32'(code);
    i_desc_done_cnt = 32'(code);
    pulse_err(4'(code));
    rd_is(a, R_STATUS, st(0, 0, 1, 4'(code)));
    repeat (3) tick();
    rd_is(a, R_STATUS,   st(0, 0, 1, 4'(code)));           // sticky
    rd_is(a, R_ERR_ADDR, 32'hAB00_0000 + 32'(code));
    rd_is(a, R_DONE_CNT, 32'(code));
  end

  // START mới xóa ERROR và ERR_CODE
  i_err_desc_addr = 32'h0000_0000;
  i_desc_done_cnt = 32'h0000_0000;
  wr32(R_CTRL, 32'h0000_0004);
  rd_is("start_clears_error", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();
  rd_is("done_after_error", R_STATUS, st(1, 0, 0, 4'd0));
endtask
