// TC_RF_002: DESC_PTR là thanh ghi RW 32 bit (kể cả [5:0], không kiểm căn lề); ghi theo byte strobe (16 mẫu);
// ghi DESC_PTR không tạo xung start và không đổi o_cfg_desc_ptr.
task automatic run_tc();
  logic [31:0] e;
  logic [31:0] data;
  string       act;

  e = 32'hDEAD_BEEF;
  wr32(R_DESC_PTR, e);
  rd_is("rw_full", R_DESC_PTR, e);

  // bit [5:0] khác 0 vẫn giữ nguyên (Register File không kiểm căn lề, Main FSM kiểm)
  e = 32'h0000_003F;
  wr32(R_DESC_PTR, e);
  rd_is("low_bits", R_DESC_PTR, e);
  e = 32'hFFFF_FFFF;
  wr32(R_DESC_PTR, e);
  rd_is("all_ones", R_DESC_PTR, e);

  for (int s = 0; s < 16; s++) begin
    data = {8'(32'h80 + s), 8'(32'h90 + s), 8'(32'hA0 + s), 8'(32'hB0 + s)};
    act  = $sformatf("strb=%b", 4'(s));
    for (int b = 0; b < 4; b++)
      if (s[b]) e[8*b +: 8] = data[8*b +: 8];
    wr32(R_DESC_PTR, data, 4'(s));
    rd_is(act, R_DESC_PTR, e);
  end

  e = 32'h0000_0000;
  wr32(R_DESC_PTR, e);
  rd_is("zero", R_DESC_PTR, e);

  check_eq_int(0, n_start, "no_side_effect", "", "o_start_pulse count");
  check_eq_int(0, n_soft, "no_side_effect", "", "o_soft_req count");
  check_eq32(0, o_cfg_desc_ptr, "no_side_effect", "", "o_cfg_desc_ptr");
  rd_is("no_side_effect", R_STATUS, 32'h0000_0000);
endtask
