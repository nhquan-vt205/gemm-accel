// TC_RF_017: chỉ giải mã addr[11:2]; bit [31:12] và [1:0] bị bỏ qua, cả khi ghi và khi đọc, cho cả CTRL, STATUS và DESC_PTR.
task automatic run_tc();
  // DESC_PTR (word 0x10) qua nhiều dạng địa chỉ
  wr32(32'h6000_0040, 32'h4040_4040);
  rd_is("alias", 32'h6000_0040, 32'h4040_4040);
  rd_is("alias", 32'h0000_0040, 32'h4040_4040);
  rd_is("alias", 32'hFFFF_F040, 32'h4040_4040);
  rd_is("alias", 32'h6000_0043, 32'h4040_4040);

  // ghi bằng địa chỉ lệch [1:0] và bit cao khác vẫn vào DESC_PTR
  wr32(32'hA5A5_A042, 32'h5A5A_5A5A);
  rd_is("alias_wr", R_DESC_PTR, 32'h5A5A_5A5A);

  // STATUS (word 1) qua địa chỉ khác
  rd_is("alias_status", 32'hFFFF_F004, 32'h0000_0000);
  rd_is("alias_status", 32'h0000_0007, 32'h0000_0000);

  // HW_CONFIG (word 0x0A) qua địa chỉ khác
  rd_is("alias_hwcfg", 32'h0000_0028, HW_CONFIG);
  rd_is("alias_hwcfg", 32'hABCD_E02B, HW_CONFIG);

  // CTRL (word 0) qua địa chỉ lệch [1:0] và bit cao khác: START vẫn có hiệu lực
  wr32(32'h8000_0003, 32'h0000_0004);
  check_eq_int(1, n_start, "alias_ctrl", "", "start count");
  check_eq32(32'h5A5A_5A5A, o_cfg_desc_ptr, "alias_ctrl", "", "o_cfg_desc_ptr");
  rd_is("alias_ctrl", R_STATUS, st(0, 1, 0, 4'd0));
  pulse_done();

  // word đầu và word cuối của cửa sổ 4 KiB không bị ghi nhầm vào DESC_PTR
  wr32(32'h6000_0FFC, 32'hFFFF_FFFF);
  wr32(32'h6000_0000, 32'h0000_0000);
  rd_is("untouched", R_DESC_PTR, 32'h5A5A_5A5A);
  rd_is("last_word", 32'h6000_0FFC, 32'h0000_0000);
endtask
