// =============================================================================
// sva/dma_sva_trackers.svh — Thanh ghi phụ theo dõi giao thức & Functional Coverage
// Được `include bên trong module dma_sva_checker
// =============================================================================

  int sva_errors = 0;

  // Bộ đếm functional coverage (tương thích cả Verilator & Questa)
  int cov_rd_4k_split    = 0;
  int cov_wr_4k_split    = 0;
  int cov_aw_before_w    = 0;
  int cov_aw_same_w      = 0;
  int cov_w_before_aw    = 0;
  int cov_wfifo_full     = 0;
  int cov_ar_stall       = 0;
  int cov_aw_stall       = 0;
  int cov_w_stall        = 0;
  int cov_r_bp           = 0;
  int cov_conc_busy      = 0;
  int cov_conc_rw_beat   = 0;

  // Task bọc lỗi để tránh lỗi nội bộ V3Localize của Verilator 5.020 trong nhánh else SVA
  task automatic sva_fail(input string rule, input string msg);
    sva_errors++;
    $display("[t = %8s] [SVA %-20s] %s | FAIL", $sformatf("%0t", $time), rule, msg);
  endtask

  // ---------------------------------------------------------------------------
  // Trạng thái theo dõi black-box (quan sát 100% từ các port ngoài của DUT)
  // ---------------------------------------------------------------------------
  logic       rd_outst;
  logic       wr_outst;
  logic       rd_cmd_act;
  logic       wr_cmd_act;
  logic       rd_abort_lat;
  logic       wr_abort_lat;
  logic       wr_abort_d1;
  int         wr_bursts_started;

  // Theo dõi số beat AW / W của burst ghi (hỗ trợ W trước / cùng / sau AW)
  logic       wr_aw_done;
  logic [7:0] wr_aw_len_lat;
  logic       wr_wlast_done;
  int         wr_wbeat_cnt;

  // Tương đương black-box của (fifo_cnt + inflight) cho AS-07 & AS-09
  int         wr_spm_to_w_cnt;

  // Tổ hợp kiểm tra tham số lệnh không hợp lệ (danh sách đóng theo Spec Mục 1)
  logic rd_params_inv;
  logic wr_params_inv;
  assign rd_params_inv = (i_rd_rows == 6'd0) || (i_rd_rwords == 6'd0) ||
                         (i_rd_stride[1:0] != 2'b00) || (i_rd_base[1:0] != 2'b00);
  assign wr_params_inv = (i_wr_rows == 6'd0) || (i_wr_rwords == 6'd0) ||
                         (i_wr_stride[1:0] != 2'b00) || (i_wr_base[1:0] != 2'b00);

  // Tín hiệu bắt tay
  logic ar_hs, r_hs, aw_hs, w_hs, b_hs, spm_rd_hs;
  assign ar_hs     = m_axi_arvalid && m_axi_arready;
  assign r_hs      = m_axi_rvalid  && m_axi_rready;
  assign aw_hs     = m_axi_awvalid && m_axi_awready;
  assign w_hs      = m_axi_wvalid  && m_axi_wready;
  assign b_hs      = m_axi_bvalid  && m_axi_bready;
  assign spm_rd_hs = o_spm_rd_valid && i_spm_rd_ready;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_outst          <= 1'b0;
      wr_outst          <= 1'b0;
      rd_cmd_act        <= 1'b0;
      wr_cmd_act        <= 1'b0;
      rd_abort_lat      <= 1'b0;
      wr_abort_lat      <= 1'b0;
      wr_abort_d1       <= 1'b0;
      wr_bursts_started <= 0;
      wr_aw_done        <= 1'b0;
      wr_aw_len_lat     <= 8'd0;
      wr_wlast_done     <= 1'b0;
      wr_wbeat_cnt      <= 0;
      wr_spm_to_w_cnt   <= 0;
    end else if (i_soft_clr) begin
      rd_outst          <= 1'b0;
      wr_outst          <= 1'b0;
      rd_cmd_act        <= 1'b0;
      wr_cmd_act        <= 1'b0;
      rd_abort_lat      <= 1'b0;
      wr_abort_lat      <= 1'b0;
      wr_abort_d1       <= 1'b0;
      wr_bursts_started <= 0;
      wr_aw_done        <= 1'b0;
      wr_aw_len_lat     <= 8'd0;
      wr_wlast_done     <= 1'b0;
      wr_wbeat_cnt      <= 0;
      wr_spm_to_w_cnt   <= 0;
    end else begin
      // Theo dõi burst outstanding (AS-03)
      if (ar_hs)
        rd_outst <= 1'b1;
      else if (r_hs && m_axi_rlast)
        rd_outst <= 1'b0;

      if (aw_hs) begin
        wr_outst          <= 1'b1;
        wr_bursts_started <= wr_bursts_started + 1;
      end else if (b_hs) begin
        wr_outst <= 1'b0;
      end

      // Vòng đời lệnh đọc & chốt abort (AS-05, AS-06)
      if (i_rd_start && !o_rd_busy) begin
        rd_cmd_act   <= 1'b1;
        rd_abort_lat <= 1'b0;
      end else if (o_rd_done || o_rd_error) begin
        rd_cmd_act   <= 1'b0;
        rd_abort_lat <= 1'b0;
      end else if (rd_cmd_act && i_rd_abort) begin
        rd_abort_lat <= 1'b1;
      end

      // Vòng đời lệnh ghi & chốt abort (AS-05, AS-06)
      if (i_wr_start && !o_wr_busy) begin
        wr_cmd_act        <= 1'b1;
        wr_abort_lat      <= 1'b0;
        wr_abort_d1       <= 1'b0;
        wr_bursts_started <= 0;
      end else if (o_wr_done || o_wr_error) begin
        wr_cmd_act        <= 1'b0;
        wr_abort_lat      <= 1'b0;
        wr_abort_d1       <= 1'b0;
        wr_bursts_started <= 0;
      end else begin
        wr_abort_d1 <= wr_abort_lat;
        if (wr_cmd_act && i_wr_abort)
          wr_abort_lat <= 1'b1;
      end

      // Bộ đếm credit WFIFO black-box (AS-07, AS-09)
      if (o_wr_done || o_wr_error) begin
        wr_spm_to_w_cnt <= 0;
      end else begin
        wr_spm_to_w_cnt <= wr_spm_to_w_cnt + (spm_rd_hs ? 1 : 0) - (w_hs ? 1 : 0);
      end

      // Theo dõi beat AW / W của burst ghi & thu thập coverage thứ tự AW-vs-W (AS-04)
      if (b_hs) begin
        wr_aw_done    <= 1'b0;
        wr_wlast_done <= 1'b0;
        wr_wbeat_cnt  <= 0;
      end else begin
        if (aw_hs) begin
          wr_aw_done    <= 1'b1;
          wr_aw_len_lat <= m_axi_awlen;
        end
        if (w_hs) begin
          wr_wbeat_cnt <= wr_wbeat_cnt + 1;
          if (m_axi_wlast)
            wr_wlast_done <= 1'b1;
        end
        if (chk_en) begin
          if (aw_hs && w_hs && m_axi_wlast)
            cov_aw_same_w <= cov_aw_same_w + 1;
          else if (aw_hs && wr_wlast_done)
            cov_w_before_aw <= cov_w_before_aw + 1;
          else if (w_hs && m_axi_wlast && wr_aw_done)
            cov_aw_before_w <= cov_aw_before_w + 1;

          // Kiểm tra AS-04 ngay khi cả AW và WLAST đều đã hoàn tất
          if (aw_hs && w_hs && m_axi_wlast) begin
            if ((wr_wbeat_cnt + 1) != (int'(m_axi_awlen) + 1))
              sva_fail("AS-04", $sformatf("W beats=%0d != AWLEN+1=%0d (same cyc)",
                                          wr_wbeat_cnt + 1, int'(m_axi_awlen) + 1));
          end else if (aw_hs && wr_wlast_done) begin
            if (wr_wbeat_cnt != (int'(m_axi_awlen) + 1))
              sva_fail("AS-04", $sformatf("W beats=%0d != AWLEN+1=%0d (W before AW)",
                                          wr_wbeat_cnt, int'(m_axi_awlen) + 1));
          end else if (w_hs && m_axi_wlast && wr_aw_done) begin
            if ((wr_wbeat_cnt + 1) != (int'(wr_aw_len_lat) + 1))
              sva_fail("AS-04", $sformatf("W beats=%0d != AWLEN+1=%0d (AW before W)",
                                          wr_wbeat_cnt + 1, int'(wr_aw_len_lat) + 1));
          end
        end
      end

      // Cập nhật bộ đếm functional coverage
      if (chk_en) begin
        if (ar_hs && (({1'b0, m_axi_araddr[11:2]} + {3'b0, m_axi_arlen}) == 11'd1023) &&
            (int'(m_axi_arlen) + 1 < MAX_BURST_BEATS))
          cov_rd_4k_split <= cov_rd_4k_split + 1;
        if (aw_hs && (({1'b0, m_axi_awaddr[11:2]} + {3'b0, m_axi_awlen}) == 11'd1023) &&
            (int'(m_axi_awlen) + 1 < MAX_BURST_BEATS))
          cov_wr_4k_split <= cov_wr_4k_split + 1;
        if (wr_spm_to_w_cnt == WFIFO_DEPTH)
          cov_wfifo_full <= cov_wfifo_full + 1;
        if (m_axi_arvalid && !m_axi_arready)
          cov_ar_stall <= cov_ar_stall + 1;
        if (m_axi_awvalid && !m_axi_awready)
          cov_aw_stall <= cov_aw_stall + 1;
        if (m_axi_wvalid && !m_axi_wready)
          cov_w_stall <= cov_w_stall + 1;
        if (m_axi_rvalid && !m_axi_rready && o_rd_busy)
          cov_r_bp <= cov_r_bp + 1;
        if (o_rd_busy && o_wr_busy)
          cov_conc_busy <= cov_conc_busy + 1;
        if (r_hs && w_hs)
          cov_conc_rw_beat <= cov_conc_rw_beat + 1;
      end
    end
  end

  task automatic print_cov_summary();
    $display("[COV] rd_4k=%0d wr_4k=%0d aw<w=%0d aw==w=%0d w<aw=%0d wfifo_full=%0d stall(ar/aw/w/rbp)=%0d/%0d/%0d/%0d conc(busy/rw)=%0d/%0d sva_err=%0d",
             cov_rd_4k_split, cov_wr_4k_split,
             cov_aw_before_w, cov_aw_same_w, cov_w_before_aw,
             cov_wfifo_full,
             cov_ar_stall, cov_aw_stall, cov_w_stall, cov_r_bp,
             cov_conc_busy, cov_conc_rw_beat, sva_errors);
  endtask
