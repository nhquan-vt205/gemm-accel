// =============================================================================
// sva/dma_sva_rules.svh — Các luật Concurrent SVA (AS-01..AS-11, BB-01..BB-08) & Cover
// Được `include bên trong module dma_sva_checker
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Concurrent SVA Properties — Các Assertion bắt buộc từ Spec (AS-01..AS-11)
  // ---------------------------------------------------------------------------

  // AS-01: Giữ ổn định valid & payload AXI khi chờ ready
  p_as01_ar_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (m_axi_arvalid && !m_axi_arready && !i_soft_clr)
      |=> (m_axi_arvalid && $stable(m_axi_araddr) && $stable(m_axi_arlen))
  ) else sva_fail("AS-01", "ARVALID/ARADDR/ARLEN changed while ARREADY=0");

  p_as01_aw_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (m_axi_awvalid && !m_axi_awready && !i_soft_clr)
      |=> (m_axi_awvalid && $stable(m_axi_awaddr) && $stable(m_axi_awlen))
  ) else sva_fail("AS-01", "AWVALID/AWADDR/AWLEN changed while AWREADY=0");

  p_as01_w_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (m_axi_wvalid && !m_axi_wready && !i_soft_clr)
      |=> (m_axi_wvalid && $stable(m_axi_wdata) && $stable(m_axi_wlast) && $stable(m_axi_wstrb))
  ) else sva_fail("AS-01", "WVALID/WDATA/WLAST/WSTRB changed while WREADY=0");

  // AS-02: Độ dài burst < MAX_BURST_BEATS, căn 4 byte, không vượt biên 4 KiB
  p_as02_ar_bounds: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    m_axi_arvalid |-> (int'(m_axi_arlen) < MAX_BURST_BEATS) &&
                      (m_axi_araddr[1:0] == 2'b00) &&
                      (({1'b0, m_axi_araddr[11:2]} + {3'b0, m_axi_arlen}) <= 11'd1023)
  ) else sva_fail("AS-02", $sformatf("AR violates len/align/4KiB: addr=0x%08x len=%0d", m_axi_araddr, m_axi_arlen));

  p_as02_aw_bounds: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    m_axi_awvalid |-> (int'(m_axi_awlen) < MAX_BURST_BEATS) &&
                      (m_axi_awaddr[1:0] == 2'b00) &&
                      (({1'b0, m_axi_awaddr[11:2]} + {3'b0, m_axi_awlen}) <= 11'd1023)
  ) else sva_fail("AS-02", $sformatf("AW violates len/align/4KiB: addr=0x%08x len=%0d", m_axi_awaddr, m_axi_awlen));

  // AS-03: Tối đa 1 burst outstanding trên mỗi kênh
  p_as03_rd_outst: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    rd_outst |-> !m_axi_arvalid
  ) else sva_fail("AS-03", "new ARVALID while previous read burst still awaiting RLAST");

  p_as03_wr_outst: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    wr_outst |-> !m_axi_awvalid
  ) else sva_fail("AS-03", "new AWVALID while previous write burst still awaiting B");

  p_as03_no_w_after_wlast: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    wr_wlast_done |-> !m_axi_wvalid
  ) else sva_fail("AS-03", "WVALID asserted after WLAST before B handshake");

  // AS-05: Loại trừ lẫn nhau giữa done/error, bao phủ busy và xung 1 chu kỳ
  p_as05_rd_mutex: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !(o_rd_done && o_rd_error)
  ) else sva_fail("AS-05", "o_rd_done and o_rd_error both asserted");

  p_as05_wr_mutex: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !(o_wr_done && o_wr_error)
  ) else sva_fail("AS-05", "o_wr_done and o_wr_error both asserted");

  p_as05_rd_busy_rise: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_rd_start && !o_rd_busy && !i_soft_clr) |=> o_rd_busy
  ) else sva_fail("AS-05", "o_rd_busy did not rise after i_rd_start");

  p_as05_wr_busy_rise: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_wr_start && !o_wr_busy && !i_soft_clr) |=> o_wr_busy
  ) else sva_fail("AS-05", "o_wr_busy did not rise after i_wr_start");

  p_as05_rd_fin_while_busy: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_rd_done || o_rd_error) |-> (o_rd_busy && rd_cmd_act)
  ) else sva_fail("AS-05", "spurious o_rd_done/o_rd_error when RD not active/busy");

  p_as05_wr_fin_while_busy: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_wr_done || o_wr_error) |-> (o_wr_busy && wr_cmd_act)
  ) else sva_fail("AS-05", "spurious o_wr_done/o_wr_error when WR not active/busy");

  p_as05_rd_idle_after_fin: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_rd_done || o_rd_error) |=> (!o_rd_busy && !o_rd_done && !o_rd_error)
  ) else sva_fail("AS-05", "RD did not drop busy/done/error cleanly after RD_FIN");

  p_as05_wr_idle_after_fin: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_wr_done || o_wr_error) |=> (!o_wr_busy && !o_wr_done && !o_wr_error)
  ) else sva_fail("AS-05", "WR did not drop busy/done/error cleanly after WR_FIN");

  // AS-06: Không bật AR/AW mới sau khi đã chốt abort_seen
  p_as06_rd_abort: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    rd_abort_lat |-> !$rose(m_axi_arvalid)
  ) else sva_fail("AS-06", "new ARVALID rose after rd abort_seen");

  p_as06_wr_abort: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    ((wr_abort_lat && wr_bursts_started > 0) || wr_abort_d1) |-> !$rose(m_axi_awvalid)
  ) else sva_fail("AS-06", "new AWVALID rose after wr abort_seen");

  // AS-07 / AS-09 (tương đương credit black-box): Giới hạn credit WFIFO
  p_as09_spm_rd_credit: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_spm_rd_valid |-> (wr_spm_to_w_cnt < WFIFO_DEPTH)
  ) else sva_fail("AS-09", $sformatf("o_spm_rd_valid with credit cnt=%0d >= WFIFO_DEPTH=%0d",
                                     wr_spm_to_w_cnt, WFIFO_DEPTH));

  p_as07_wfifo_bounds: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (wr_spm_to_w_cnt >= 0) && (wr_spm_to_w_cnt <= WFIFO_DEPTH)
  ) else sva_fail("AS-07", $sformatf("black-box WFIFO credit out of bounds: %0d", wr_spm_to_w_cnt));

  p_as07_no_w_empty: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    m_axi_wvalid |-> (wr_spm_to_w_cnt > 0)
  ) else sva_fail("AS-07", "m_axi_wvalid asserted while black-box WFIFO credit cnt == 0");

  // AS-08: i_soft_clr -> cả hai kênh về IDLE ở chu kỳ kế
  p_as08_soft_clr: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr |=> (!o_rd_busy && !o_wr_busy &&
                    !m_axi_arvalid && !m_axi_awvalid && !m_axi_wvalid &&
                    !o_spm_wr_valid && !o_spm_rd_valid && !o_desc_valid &&
                    !o_rd_done && !o_rd_error && !o_wr_done && !o_wr_error)
  ) else sva_fail("AS-08", "DMA outputs not IDLE on cycle after i_soft_clr");

  // AS-10: Tham số lệnh không hợp lệ -> báo error ngay chu kỳ kế, không phát AXI/SPM/DESC
  p_as10_rd_invalid: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_rd_start && !o_rd_busy && !i_soft_clr && rd_params_inv)
      |=> (o_rd_busy && o_rd_error && !o_rd_done &&
           !m_axi_arvalid && !o_spm_wr_valid && !o_desc_valid)
  ) else sva_fail("AS-10", "invalid RD command did not report 1-cycle o_rd_error cleanly");

  p_as10_wr_invalid: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_wr_start && !o_wr_busy && !i_soft_clr && wr_params_inv)
      |=> (o_wr_busy && o_wr_error && !o_wr_done &&
           !m_axi_awvalid && !m_axi_wvalid && !o_spm_rd_valid)
  ) else sva_fail("AS-10", "invalid WR command did not report 1-cycle o_wr_error cleanly");

  // AS-11: Các tín hiệu hằng số AXI4 luôn giữ đúng ở MỌI chu kỳ (kể cả khi reset)
  p_as11_axi_const: assert property (
    @(posedge clk) disable iff (!chk_en)
    (m_axi_bready  === 1'b1)  &&
    (m_axi_arsize  === 3'b010) &&
    (m_axi_awsize  === 3'b010) &&
    (m_axi_arburst === 2'b01)  &&
    (m_axi_awburst === 2'b01)  &&
    (m_axi_wstrb   === 4'b1111)
  ) else sva_fail("AS-11", $sformatf("const AXI violation: bready=%b size=%b/%b burst=%b/%b strb=%b",
                                     m_axi_bready, m_axi_arsize, m_axi_awsize,
                                     m_axi_arburst, m_axi_awburst, m_axi_wstrb));

  // ---------------------------------------------------------------------------
  // 2. Các SVA Black-Box Giao diện Bổ sung (BB-01..BB-08)
  // ---------------------------------------------------------------------------

  // BB-01: o_spm_wr_buf == 3 không hợp lệ
  p_bb01_spm_buf: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_spm_wr_valid |-> (o_spm_wr_buf != 2'd3)
  ) else sva_fail("BB-01", "o_spm_wr_valid asserted with invalid o_spm_wr_buf=3");

  // BB-02: o_spm_wr_valid và o_desc_valid loại trừ lẫn nhau
  p_bb02_spm_desc_mutex: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !(o_spm_wr_valid && o_desc_valid)
  ) else sva_fail("BB-02", "o_spm_wr_valid and o_desc_valid asserted simultaneously");

  // BB-03: Biên địa chỉ ghi scratchpad (A/B: 0..255, BIAS: 0..31)
  p_bb03_spm_addr_bounds: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_spm_wr_valid |-> ((o_spm_wr_buf == 2'd2) ? (o_spm_wr_addr < 10'd32) : (o_spm_wr_addr < 10'd256))
  ) else sva_fail("BB-03", $sformatf("SPM wr addr out of bounds: buf=%0d addr=%0d",
                                     o_spm_wr_buf, o_spm_wr_addr));

  // BB-04: m_axi_rready phụ thuộc i_spm_wr_ready và trạng thái bận của RD
  p_bb04_rready_bp: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (!i_spm_wr_ready) |-> (!m_axi_rready && !o_spm_wr_valid && !o_desc_valid)
  ) else sva_fail("BB-04", "m_axi_rready/o_spm_wr_valid/o_desc_valid active when i_spm_wr_ready=0");

  p_bb04_rready_idle: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (!o_rd_busy) |-> !m_axi_rready
  ) else sva_fail("BB-04", "m_axi_rready asserted while o_rd_busy=0");

  // BB-05: o_spm_wr_valid và o_desc_valid chỉ bật khi có bắt tay R
  p_bb05_wr_requires_r_hs: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_spm_wr_valid || o_desc_valid) |-> (m_axi_rvalid && m_axi_rready)
  ) else sva_fail("BB-05", "o_spm_wr_valid or o_desc_valid without R handshake");

  // BB-06: Dữ liệu đi thẳng không đảo byte
  p_bb06_spm_data_pass: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_spm_wr_valid |-> (o_spm_wr_data === m_axi_rdata)
  ) else sva_fail("BB-06", "o_spm_wr_data != m_axi_rdata");

  p_bb06_desc_data_pass: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_desc_valid |-> (o_desc_data === m_axi_rdata)
  ) else sva_fail("BB-06", "o_desc_data != m_axi_rdata");

  // BB-07: Không phát yêu cầu AXI/SPM khi kênh tương ứng đang rảnh
  p_bb07_idle_quiet_rd: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (!o_rd_busy) |-> (!m_axi_arvalid && !o_spm_wr_valid && !o_desc_valid)
  ) else sva_fail("BB-07", "RD control outputs active while o_rd_busy=0");

  p_bb07_idle_quiet_wr: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (!o_wr_busy) |-> (!m_axi_awvalid && !m_axi_wvalid && !o_spm_rd_valid)
  ) else sva_fail("BB-07", "WR control outputs active while o_wr_busy=0");

  // BB-08: Đầu ra điều khiển không chứa X/Z sau khi nhả reset
  p_bb08_no_x_ctrl: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !$isunknown({o_rd_busy, o_rd_done, o_rd_error,
                 o_wr_busy, o_wr_done, o_wr_error,
                 m_axi_arvalid, m_axi_rready,
                 m_axi_awvalid, m_axi_wvalid, m_axi_bready,
                 o_spm_wr_valid, o_spm_rd_valid, o_desc_valid})
  ) else sva_fail("BB-08", "X/Z detected on DMA control outputs");

  // ---------------------------------------------------------------------------
  // 3. Native SVA Cover Properties (tương thích Verilator 5.020 + Questa)
  // ---------------------------------------------------------------------------
  c_rd_4k_split:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    ar_hs && (({1'b0, m_axi_araddr[11:2]} + {3'b0, m_axi_arlen}) == 11'd1023));
  c_wr_4k_split:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    aw_hs && (({1'b0, m_axi_awaddr[11:2]} + {3'b0, m_axi_awlen}) == 11'd1023));
  c_wfifo_full:   cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    wr_spm_to_w_cnt == WFIFO_DEPTH);
  c_aw_same_w:    cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    aw_hs && w_hs && m_axi_wlast);
  c_w_before_aw:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    aw_hs && wr_wlast_done);
  c_conc_rw_beat: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    r_hs && w_hs);
