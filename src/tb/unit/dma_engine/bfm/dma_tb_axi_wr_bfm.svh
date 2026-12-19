// =============================================================================
// bfm/dma_tb_axi_wr_bfm.svh — Mô hình AXI4 Slave BFM Kênh Ghi (AW + W + B)
// Hỗ trợ W đến trước AW; được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  int          aw_wait_cnt = 0;
  int          w_wait_cnt  = 0;
  bit          aw_seen     = 1'b0;
  logic [31:0] aw_addr_lat = 32'd0;
  int          aw_len_lat  = 0;
  bit          w_seen_last = 1'b0;
  logic [31:0] w_buf_data[$];
  logic [3:0]  w_buf_strb[$];
  bit          b_pending   = 1'b0;
  int          b_wait_cnt  = 0;
  logic [1:0]  b_resp_pend = 2'b00;

  always @(posedge clk) begin
    if (!rst_n) begin
      m_axi_awready <= (cfg_aw_mode == AXI_FIXED && cfg_aw_delay == 0);
      m_axi_wready  <= (cfg_w_mode  == AXI_FIXED && cfg_w_delay  == 0);
      m_axi_bvalid  <= 1'b0;
      m_axi_bresp   <= 2'b00;
      aw_wait_cnt    = cfg_aw_delay;
      w_wait_cnt     = cfg_w_delay;
      aw_seen        = 1'b0;
      w_seen_last    = 1'b0;
      w_buf_data.delete();
      w_buf_strb.delete();
      b_pending      = 1'b0;
      b_wait_cnt     = 0;
      b_resp_pend    = 2'b00;
    end else begin
      bit          b_hs;
      int unsigned w_rnd;
      w_rnd = prng_step(rng_wr_state);

      // 1. Theo dõi bắt tay B
      b_hs = (m_axi_bvalid && m_axi_bready);
      if (b_hs) begin
        m_axi_bvalid <= 1'b0;
      end

      // 2. Theo dõi bắt tay AW
      if (m_axi_awvalid && m_axi_awready) begin
        burst_rec_t rec;
        rec.addr  = m_axi_awaddr;
        rec.beats = int'(m_axi_awlen) + 1;
        rec.cycle = cyc;
        aw_log.push_back(rec);

        aw_seen     = 1'b1;
        aw_addr_lat = m_axi_awaddr;
        aw_len_lat  = int'(m_axi_awlen);
      end

      // 3. Theo dõi bắt tay W
      if (m_axi_wvalid && m_axi_wready) begin
        w_buf_data.push_back(m_axi_wdata);
        w_buf_strb.push_back(m_axi_wstrb);
        if (m_axi_wlast) begin
          w_seen_last = 1'b1;
        end
      end

      // 4. Ghi vào DRAM và lên lịch phản hồi B khi CẢ AW và WLAST đều đã xong
      if (aw_seen && w_seen_last) begin
        int         exp_beats;
        int         got_beats;
        logic [1:0] resp_val;
        int         b_delay;

        exp_beats = aw_len_lat + 1;
        got_beats = w_buf_data.size();
        if (proto_chk_en && (got_beats != exp_beats)) begin
          proto_fail("AS-04", $sformatf("W beats exp=%0d act=%0d addr=0x%08x",
                                        exp_beats, got_beats, aw_addr_lat));
        end

        for (int k = 0; k < got_beats; k++) begin
          logic [31:0] waddr;
          waddr = aw_addr_lat + (32'(k) << 2);
          dram_mem[waddr] = w_buf_data[k];
        end

        resp_val = 2'b00;
        if (flt_bresp_en && wr_burst_idx == flt_bresp_burst)
          resp_val = flt_bresp_val;
        wr_burst_idx = wr_burst_idx + 1;

        if (cfg_b_mode == AXI_FIXED)
          b_delay = cfg_b_delay;
        else begin
          w_rnd = prng_step(w_rnd);
          b_delay = (cfg_b_max_delay > 0) ? int'(w_rnd % 32'(cfg_b_max_delay + 1)) : 0;
        end

        if (b_delay == 0) begin
          m_axi_bvalid <= 1'b1;
          m_axi_bresp  <= resp_val;
          b_pending     = 1'b0;
        end else begin
          b_pending     = 1'b1;
          b_wait_cnt    = b_delay;
          b_resp_pend   = resp_val;
        end

        aw_seen     = 1'b0;
        w_seen_last = 1'b0;
        w_buf_data.delete();
        w_buf_strb.delete();
      end else if (b_pending && !m_axi_bvalid) begin
        if (b_wait_cnt > 1) begin
          b_wait_cnt = b_wait_cnt - 1;
        end else begin
          m_axi_bvalid <= 1'b1;
          m_axi_bresp  <= b_resp_pend;
          b_pending     = 1'b0;
        end
      end

      // 5. Cập nhật AWREADY cho chu kỳ kế
      if (cfg_aw_mode == AXI_FIXED) begin
        if (cfg_aw_delay == 0) begin
          m_axi_awready <= 1'b1;
          aw_wait_cnt    = 0;
        end else if (m_axi_awvalid && m_axi_awready) begin
          m_axi_awready <= 1'b0;
          aw_wait_cnt    = cfg_aw_delay;
        end else if (m_axi_awvalid && !m_axi_awready) begin
          if (aw_wait_cnt > 1) begin
            aw_wait_cnt    = aw_wait_cnt - 1;
            m_axi_awready <= 1'b0;
          end else begin
            m_axi_awready <= 1'b1;
          end
        end else begin
          m_axi_awready <= 1'b0;
          aw_wait_cnt    = cfg_aw_delay;
        end
      end else begin
        w_rnd = prng_step(w_rnd);
        m_axi_awready <= (int'(w_rnd % 32'd100) < cfg_aw_ready_pct);
      end

      // 6. Cập nhật WREADY cho chu kỳ kế
      if (cfg_w_mode == AXI_FIXED) begin
        if (cfg_w_delay == 0) begin
          m_axi_wready <= 1'b1;
          w_wait_cnt    = 0;
        end else if (m_axi_wvalid && m_axi_wready) begin
          m_axi_wready <= 1'b0;
          w_wait_cnt    = cfg_w_delay;
        end else if (m_axi_wvalid && !m_axi_wready) begin
          if (w_wait_cnt > 1) begin
            w_wait_cnt    = w_wait_cnt - 1;
            m_axi_wready <= 1'b0;
          end else begin
            m_axi_wready <= 1'b1;
          end
        end else begin
          m_axi_wready <= 1'b0;
          w_wait_cnt    = cfg_w_delay;
        end
      end else begin
        w_rnd = prng_step(w_rnd);
        m_axi_wready <= (int'(w_rnd % 32'd100) < cfg_w_ready_pct);
      end
      rng_wr_state <= w_rnd;
    end
  end
