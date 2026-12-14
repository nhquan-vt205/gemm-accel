// =============================================================================
// bfm/dma_tb_spm_bfm.svh — Mô hình Scratchpad SRAM BFM & Descriptor Monitor
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  always @(posedge clk) begin
    if (!rst_n) begin
      i_spm_wr_ready  <= 1'b1;
      i_spm_rd_ready  <= 1'b1;
      i_spm_rd_rvalid <= 1'b0;
      i_spm_rd_rdata  <= 32'd0;
    end else begin
      // 1. Cổng ghi scratchpad (A, B, BIAS)
      if (o_spm_wr_valid && i_spm_wr_ready) begin
        spm_wr_rec_t wrec;
        wrec.buf_id = o_spm_wr_buf;
        wrec.bank   = o_spm_wr_bank;
        wrec.addr   = o_spm_wr_addr;
        wrec.data   = o_spm_wr_data;
        wrec.cycle  = cyc;
        spm_wr_log.push_back(wrec);

        if (proto_chk_en) begin
          if (o_spm_wr_buf == 2'd3)
            proto_fail("SPM-BUF", "o_spm_wr_buf=3 is invalid");
          else if ((o_spm_wr_buf == DST_A || o_spm_wr_buf == DST_B) && o_spm_wr_addr >= 10'd256)
            proto_fail("SPM-ADDR", $sformatf("buf=%0d addr=%0d >= 256", o_spm_wr_buf, o_spm_wr_addr));
          else if (o_spm_wr_buf == DST_BIAS && o_spm_wr_addr >= 10'd32)
            proto_fail("SPM-ADDR", $sformatf("BIAS addr=%0d >= 32", o_spm_wr_addr));
        end

        case (o_spm_wr_buf)
          DST_A:    spm_a[o_spm_wr_bank][o_spm_wr_addr[7:0]]    = o_spm_wr_data;
          DST_B:    spm_b[o_spm_wr_bank][o_spm_wr_addr[7:0]]    = o_spm_wr_data;
          DST_BIAS: spm_bias[o_spm_wr_bank][o_spm_wr_addr[4:0]] = o_spm_wr_data;
          default:  ;
        endcase
      end

      // 2. Cổng xuất descriptor (FETCH: dst = 3)
      if (o_desc_valid) begin
        desc_rec_t drec;
        drec.idx   = o_desc_idx;
        drec.data  = o_desc_data;
        drec.cycle = cyc;
        desc_log.push_back(drec);
        desc_buf[o_desc_idx] = o_desc_data;
      end

      // 3. Cổng đọc scratchpad (C): độ trễ đọc đúng 1 chu kỳ
      if (o_spm_rd_valid && i_spm_rd_ready) begin
        spm_rd_rec_t rrec;
        rrec.bank  = o_spm_rd_bank;
        rrec.addr  = o_spm_rd_addr;
        rrec.cycle = cyc;
        spm_rd_log.push_back(rrec);
        i_spm_rd_rvalid <= 1'b1;
        i_spm_rd_rdata  <= spm_c[o_spm_rd_bank][o_spm_rd_addr];
      end else begin
        i_spm_rd_rvalid <= 1'b0;
      end

      // 4. Tùy chọn tạo backpressure trên i_spm_wr_ready (mặc định luôn bằng 1)
      if (cfg_spm_wr_stall_en) begin
        int unsigned s_rnd;
        s_rnd = prng_step(rng_spm_state);
        i_spm_wr_ready <= (int'(s_rnd % 32'd100) < cfg_spm_wr_ready_pct);
        rng_spm_state  <= s_rnd;
      end else begin
        i_spm_wr_ready <= 1'b1;
      end
      i_spm_rd_ready <= 1'b1;
    end
  end
