// TC_RF_016: thông lượng liên tục (spec mục Timing): ghi 1 lệnh / 3 chu kỳ, đọc 1 lệnh / 2 chu kỳ (bready = rready = 1).
task automatic run_tc();
  int          prev;
  string       act;

  prev = 0;
  for (int i = 0; i < 8; i++) begin
    wr32(R_DESC_PTR, 32'hD000_0000 | 32'(i));
    if (i > 0) begin
      act = $sformatf("write %0d", i);
      check_eq_int(3, aw_hs_cyc - prev, act, "bready=1", "cycles between AW handshakes");
    end
    prev = aw_hs_cyc;
  end

  prev = 0;
  for (int i = 0; i < 8; i++) begin
    rd_is($sformatf("read %0d", i), R_DESC_PTR, 32'hD000_0007);
    if (i > 0) begin
      act = $sformatf("read %0d", i);
      check_eq_int(2, ar_hs_cyc - prev, act, "rready=1", "cycles between AR handshakes");
    end
    prev = ar_hs_cyc;
  end
endtask
