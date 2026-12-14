// =============================================================================
// bfm/dma_tb_axi_rd_bfm.svh — Mô hình AXI4 Slave BFM Kênh Đọc (AR + R)
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  int      ar_wait_cnt = 0;
  rd_req_t rq[$];

  function automatic logic [1:0] calc_rresp(input int burst_id, input int beat_idx);
    if (flt_rresp_en && burst_id == flt_rresp_burst && beat_idx == flt_rresp_beat)
      return flt_rresp_val;
    return 2'b00;
  endfunction

  always @(posedge clk) begin
    if (!rst_n) begin
      m_axi_arready <= (cfg_ar_mode == AXI_FIXED && cfg_ar_delay == 0);
      m_axi_rvalid  <= 1'b0;
      m_axi_rdata   <= 32'd0;
      m_axi_rresp   <= 2'b00;
      m_axi_rlast   <= 1'b0;
      ar_wait_cnt    = cfg_ar_delay;
      rq.delete();
    end else begin
      bit          r_hs;
      bit          r_bus_free;
      int unsigned r_rnd;
      r_rnd = prng_step(rng_rd_state);

      // 1. Theo dõi bắt tay beat R tại cạnh lên
      r_hs = (m_axi_rvalid && m_axi_rready);
      if (r_hs) begin
        if (rq.size() > 0) begin
          if (m_axi_rlast) begin
            void'(rq.pop_front());
          end else begin
            rq[0].beat = rq[0].beat + 1;
            if (cfg_r_mode == AXI_FIXED)
              rq[0].gap_left = cfg_r_gap;
            else
              rq[0].gap_left = 0;
          end
        end
      end

      // 2. Theo dõi bắt tay địa chỉ AR tại cạnh lên
      if (m_axi_arvalid && m_axi_arready) begin
        burst_rec_t rec;
        rd_req_t    req;
        int         nb;
        nb = int'(m_axi_arlen) + 1;

        rec.addr  = m_axi_araddr;
        rec.beats = nb;
        rec.cycle = cyc;
        ar_log.push_back(rec);

        req.addr       = m_axi_araddr;
        req.nb         = nb;
        req.beat       = 0;
        req.burst_id   = rd_burst_idx;
        req.rlast_beat = nb - 1;
        if (flt_rlast_en && rd_burst_idx == flt_rlast_burst)
          req.rlast_beat = flt_rlast_beat;
        if (cfg_r_mode == AXI_FIXED)
          req.gap_left = cfg_r_lat;
        else begin
          r_rnd = prng_step(r_rnd);
          req.gap_left = int'(r_rnd % 32'd3);
        end

        rd_burst_idx = rd_burst_idx + 1;
        rq.push_back(req);
      end

      // 3. Cập nhật ARREADY cho chu kỳ kế
      if (cfg_ar_mode == AXI_FIXED) begin
        if (cfg_ar_delay == 0) begin
          m_axi_arready <= 1'b1;
          ar_wait_cnt    = 0;
        end else if (m_axi_arvalid && m_axi_arready) begin
          m_axi_arready <= 1'b0;
          ar_wait_cnt    = cfg_ar_delay;
        end else if (m_axi_arvalid && !m_axi_arready) begin
          if (ar_wait_cnt > 1) begin
            ar_wait_cnt    = ar_wait_cnt - 1;
            m_axi_arready <= 1'b0;
          end else begin
            m_axi_arready <= 1'b1;
          end
        end else begin
          m_axi_arready <= 1'b0;
          ar_wait_cnt    = cfg_ar_delay;
        end
      end else begin
        r_rnd = prng_step(r_rnd);
        m_axi_arready <= (int'(r_rnd % 32'd100) < cfg_ar_ready_pct);
      end

      // 4. Cập nhật kênh R cho chu kỳ kế (giữ nguyên khi RVALID=1 && RREADY=0)
      r_bus_free = (!m_axi_rvalid || r_hs);
      if (r_bus_free) begin
        if (rq.size() == 0) begin
          m_axi_rvalid <= 1'b0;
          m_axi_rlast  <= 1'b0;
        end else begin
          bit send_now;
          send_now = 1'b0;
          if (rq[0].gap_left > 0) begin
            rq[0].gap_left = rq[0].gap_left - 1;
            send_now = 1'b0;
          end else if (cfg_r_mode == AXI_FIXED) begin
            send_now = 1'b1;
          end else begin
            r_rnd = prng_step(r_rnd);
            send_now = (int'(r_rnd % 32'd100) < cfg_r_valid_pct);
          end

          if (send_now) begin
            logic [31:0] beat_addr;
            beat_addr     = rq[0].addr + (32'(rq[0].beat) << 2);
            m_axi_rvalid <= 1'b1;
            m_axi_rdata  <= dram_read_word(beat_addr);
            m_axi_rresp  <= calc_rresp(rq[0].burst_id, rq[0].beat);
            m_axi_rlast  <= (rq[0].beat == rq[0].rlast_beat);
          end else begin
            m_axi_rvalid <= 1'b0;
            m_axi_rlast  <= 1'b0;
          end
        end
      end
      rng_rd_state <= r_rnd;
    end
  end
