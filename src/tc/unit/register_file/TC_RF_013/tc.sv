// TC_RF_013: AW và W đến lệch nhau 0..3 chu kỳ theo cả hai thứ tự (16 tổ hợp); wr_fire sau bắt tay muộn 1 chu kỳ.
// Dùng DESC_PTR làm thanh ghi đích.
task automatic run_tc();
  logic [31:0] data;
  string       act;
  for (int a = 0; a < 4; a++) begin
    for (int w = 0; w < 4; w++) begin
      data = 32'h1000_0000 | (32'(a) << 8) | 32'(w);
      act  = $sformatf("skew aw=%0d w=%0d", a, w);
      axi_write(R_DESC_PTR, data, 4'hF, a, w, 0, 1);
      chk_bresp(act);
      chk_fire_latency(act);
      rd_is(act, R_DESC_PTR, data);
    end
  end
  // 16 cặp độ trễ (a,w): 6 cặp a<w, 6 cặp w<a, 4 cặp a=w.
  check_eq_int(6, u_sva.cov_aw_first,  "skew", "coverage", "AW first");
  check_eq_int(6, u_sva.cov_w_first,   "skew", "coverage", "W first");
  check_eq_int(4, u_sva.cov_aw_w_same, "skew", "coverage", "same cycle");
endtask
