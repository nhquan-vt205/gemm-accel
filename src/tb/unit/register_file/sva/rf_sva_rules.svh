// =============================================================================
// sva/rf_sva_rules.svh — Các luật Concurrent SVA (AS-01..AS-10, BB-01..BB-06) & Cover
// Được `include bên trong module rf_sva_checker
//
// AS-xx: assertion bắt buộc của spec, viết lại ở mức port (RTL cũng có bản white-box trong `ifdef SIM).
//   AS-04, AS-09 chỉ quan sát được qua lần đọc STATUS; AS-06 là giả thiết về FSM nên ở đây nó kiểm stimulus
//   của chính TB.
// BB-xx: luật black-box bổ sung rút từ spec.
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Assertion bắt buộc từ Spec (AS-01..AS-10)
  // ---------------------------------------------------------------------------

  // AS-01: bvalid && !bready -> bvalid ở chu kỳ sau
  p_as01_b_hold: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (s_axi_bvalid && !s_axi_bready) |=> s_axi_bvalid
  ) else sva_fail("AS-01", "bvalid dropped before bready");

  // AS-02: rvalid && !rready -> rvalid ở chu kỳ sau và rdata không đổi
  p_as02_r_hold: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (s_axi_rvalid && !s_axi_rready) |=> (s_axi_rvalid && $stable(s_axi_rdata))
  ) else sva_fail("AS-02", "rvalid dropped or rdata changed before rready");

  // AS-03: o_start_pulse -> chu kỳ trước không bận
  p_as03_start_idle: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_start_pulse |-> !$past(busy_view)
  ) else sva_fail("AS-03", "o_start_pulse while a job was in flight");

  // AS-04: STATUS đọc ra có tối đa một trong DONE, BUSY, ERROR
  p_as04_status_onehot: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (s_axi_rvalid && rd_word == W_STATUS) |-> $onehot0(s_axi_rdata[2:0])
  ) else sva_fail("AS-04", $sformatf("STATUS[2:0]=%b has more than one flag", s_axi_rdata[2:0]));

  // AS-05: bản chụp DESC_PTR không đổi trong suốt tác vụ (xem docs/verification/register_file_vplan.md)
  p_as05_cfg_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (busy_view && $past(busy_view)) |-> $stable(o_cfg_desc_ptr)
  ) else sva_fail("AS-05", "o_cfg_desc_ptr changed while busy");

  // AS-06 (giả thiết về FSM): i_done_pulse / i_err_pulse chỉ khi đang bận
  p_as06_fin_busy: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_done_pulse || i_err_pulse) |-> busy_view
  ) else sva_fail("AS-06", "TB drove i_done_pulse/i_err_pulse while not busy");

  // AS-07: bresp, rresp luôn OKAY
  p_as07_bresp: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_bvalid |-> (s_axi_bresp == 2'b00)
  ) else sva_fail("AS-07", $sformatf("bresp=%b != OKAY", s_axi_bresp));

  p_as07_rresp: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_rvalid |-> (s_axi_rresp == 2'b00)
  ) else sva_fail("AS-07", $sformatf("rresp=%b != OKAY", s_axi_rresp));

  // AS-08: không đồng thời o_start_pulse và o_soft_req
  p_as08_start_soft: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !(o_start_pulse && o_soft_req)
  ) else sva_fail("AS-08", "o_start_pulse and o_soft_req in the same cycle");

  // AS-09: STATUS[7:4] <= 4; STATUS[7:4] != 0 -> STATUS[2] = 1
  p_as09_err_code: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (s_axi_rvalid && rd_word == W_STATUS) |->
      ((s_axi_rdata[7:4] <= 4'd4) && (s_axi_rdata[7:4] == 4'd0 || s_axi_rdata[2]))
  ) else sva_fail("AS-09", $sformatf("STATUS=0x%08x has an invalid ERR_CODE", s_axi_rdata));

  // AS-10: đọc CTRL, vùng dự trữ, offset ngoài bản đồ trả 0
  p_as10_read_zero: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (s_axi_rvalid && !reads_nonzero(rd_word)) |-> (s_axi_rdata == 32'd0)
  ) else sva_fail("AS-10", $sformatf("read of word 0x%03x returned 0x%08x", rd_word, s_axi_rdata));

  // ---------------------------------------------------------------------------
  // 2. Luật Black-Box bổ sung từ Spec (BB-01..BB-06)
  // ---------------------------------------------------------------------------

  // BB-01: tối đa một lệnh ghi đang xử lý: B đang treo thì không nhận AW/W mới
  p_bb01_one_write: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_bvalid |-> (!s_axi_awready && !s_axi_wready)
  ) else sva_fail("BB-01", "AW/W ready while B pending");

  // BB-02: tối đa một lệnh đọc đang xử lý: R đang treo thì không nhận AR mới
  p_bb02_one_read: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_rvalid |-> !s_axi_arready
  ) else sva_fail("BB-02", "AR ready while R pending");

  // BB-03: không X/Z trên output sau reset
  p_bb03_no_x: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !$isunknown({s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_bresp, s_axi_arready,
                 s_axi_rvalid, s_axi_rresp, s_axi_rdata, o_start_pulse, o_soft_req, o_cfg_desc_ptr})
  ) else sva_fail("BB-03", "X/Z on an output");

  // BB-04: o_start_pulse, o_soft_req là xung đúng 1 chu kỳ
  p_bb04_start_1cyc: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_start_pulse |=> !o_start_pulse
  ) else sva_fail("BB-04", "o_start_pulse longer than 1 cycle");

  p_bb04_soft_1cyc: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_soft_req |=> !o_soft_req
  ) else sva_fail("BB-04", "o_soft_req longer than 1 cycle");

  // BB-05: chỉ chấp nhận START khi rảnh hẳn: chu kỳ trước không soft_busy, không soft_clr, không soft_req
  p_bb05_accept_cond: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_start_pulse |-> (!$past(i_soft_busy) && !$past(i_soft_clr) && !$past(o_soft_req))
  ) else sva_fail("BB-05", "START accepted while soft reset pending or in progress");

  // BB-06: o_start_pulse / o_soft_req xuất hiện cùng chu kỳ bvalid của lệnh ghi CTRL (spec Timing)
  p_bb06_pulse_with_b: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_start_pulse || o_soft_req) |-> s_axi_bvalid
  ) else sva_fail("BB-06", "o_start_pulse/o_soft_req without bvalid in the same cycle");

  // ---------------------------------------------------------------------------
  // 3. Native SVA Cover Properties (tương thích Verilator 5.020 + Questa)
  // ---------------------------------------------------------------------------
  c_b_backpressure: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_bvalid && !s_axi_bready);
  c_r_backpressure: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_rvalid && !s_axi_rready);
  c_aw_before_w:    cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_awvalid && s_axi_awready && !s_axi_wvalid);
  c_w_before_aw:    cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    s_axi_wvalid && s_axi_wready && !s_axi_awvalid);
  c_start:          cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_start_pulse);
  c_soft_req_busy:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    o_soft_req && $past(busy_view));
  c_sclr_busy:      cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr && busy_view);
  c_sclr_and_done:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr && i_done_pulse);
