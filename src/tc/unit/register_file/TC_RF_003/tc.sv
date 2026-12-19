// TC_RF_003: ghi vào thanh ghi RO và offset dự trữ không đổi gì và vẫn trả OKAY; offset dự trữ và CTRL đọc 0.
task automatic run_tc();
  logic [31:0] offs [21];
  string       act;

  offs = '{32'h04, 32'h08, 32'h0C, 32'h10, 32'h14, 32'h18, 32'h1C, 32'h20, 32'h24, 32'h28, 32'h2C,
           32'h30, 32'h34, 32'h38, 32'h3C, 32'h44, 32'h48, 32'h4C, 32'h100, 32'h800, 32'hFFC};

  wr32(R_DESC_PTR, 32'h5000_0040);
  i_err_desc_addr = 32'h1111_1111;
  i_desc_done_cnt = 32'h0000_0003;

  // ghi 0xFFFF_FFFF vào mọi offset không phải CTRL/DESC_PTR: wr32 kiểm bresp = OKAY
  for (int i = 0; i < 21; i++) wr32(BASE + offs[i], 32'hFFFF_FFFF);

  // không có tác dụng phụ
  check_eq_int(0, n_start, "ignored", "", "o_start_pulse count");
  check_eq_int(0, n_soft, "ignored", "", "o_soft_req count");
  rd_is("status",   R_STATUS,   32'h0000_0000);
  rd_is("hw_cfg",   R_HW_CFG,   HW_CONFIG);
  rd_is("perf_tot", R_PERF_TOT, 32'h0000_0000);
  rd_is("perf_ld",  R_PERF_LD,  32'h0000_0000);
  rd_is("perf_cmp", R_PERF_CMP, 32'h0000_0000);
  rd_is("perf_st",  R_PERF_ST,  32'h0000_0000);
  rd_is("desc_ptr", R_DESC_PTR, 32'h5000_0040);
  rd_is("err_addr", R_ERR_ADDR, 32'h1111_1111);
  rd_is("done_cnt", R_DONE_CNT, 32'h0000_0003);

  // offset dự trữ và CTRL đọc 0
  rd_is("ctrl", R_CTRL, 32'h0000_0000);
  for (int i = 0; i < 8; i++) begin   // 0x08 .. 0x24
    act = $sformatf("reserved 0x%03h", 32'h08 + 4 * i);
    rd_is(act, BASE + 32'h08 + 32'(4 * i), 32'h0000_0000);
  end
  rd_is("reserved 0x03C", BASE + 32'h3C,  32'h0000_0000);
  rd_is("reserved 0x04C", BASE + 32'h4C,  32'h0000_0000);
  rd_is("reserved 0x100", BASE + 32'h100, 32'h0000_0000);
  rd_is("reserved 0x800", BASE + 32'h800, 32'h0000_0000);
  rd_is("reserved 0xFFC", BASE + 32'hFFC, 32'h0000_0000);
endtask
