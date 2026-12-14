// =============================================================================
// bfm/vpu_tb_sram_bfm.svh — BIAS SRAM Read BFM (trễ 1 chu kỳ) & C SRAM Write BFM
// Được `include bên trong module tb_gemm_vpu
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. BIAS SRAM Read BFM: dữ liệu về đúng 1 chu kỳ sau o_bias_rd_en = 1
  //    Khi không đọc hoặc cột không hợp lệ: trả BIAS_POISON (kiểm cách ly)
  // ---------------------------------------------------------------------------
  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int c = 0; c < P; c++) begin
        i_bias_rd_data[32*c +: 32] <= bias_poison_en ? BIAS_POISON : 32'd0;
      end
    end else begin
      if (o_bias_rd_en) begin
        bias_rd_rec_t rec;
        rec.col   = o_bias_rd_col;
        rec.cycle = cyc;
        bias_rd_log.push_back(rec);

        for (int c = 0; c < P; c++) begin
          int j;
          j = int'(o_bias_rd_col) + c;
          if (j < 32 && bias_valid[j]) begin
            i_bias_rd_data[32*c +: 32] <= bias_mem[j];
          end else begin
            i_bias_rd_data[32*c +: 32] <= bias_poison_en ? (BIAS_POISON ^ 32'(c)) : 32'd0;
          end
        end
      end else begin
        for (int c = 0; c < P; c++) begin
          i_bias_rd_data[32*c +: 32] <= bias_poison_en ? (BIAS_POISON ^ 32'(cyc + c)) : 32'd0;
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 2. C SRAM Write BFM: ngữ nghĩa bảng 3-3 spec VPU
  //    fmt = 0 (INT32): word {i[4:0], j[4:0]}   <- o_c_wr_data[32c +: 32]
  //    fmt = 1 (INT8) : word {i[4:0], 2'b00, j[4:2]}, byte j[1:0] <- o_c_wr_data[8c +: 8]
  // ---------------------------------------------------------------------------
  always @(posedge clk) begin
    if (rst_n && o_c_wr_en) begin
      vpu_wr_rec_t wrec;
      wrec.fmt   = o_c_wr_fmt;
      wrec.row   = o_c_wr_row;
      wrec.col   = o_c_wr_col;
      wrec.mask  = o_c_wr_mask;
      wrec.data  = o_c_wr_data;
      wrec.cycle = cyc;
      wr_log.push_back(wrec);

      for (int c = 0; c < P; c++) begin
        if (o_c_wr_mask[c]) begin
          int j;
          int waddr;
          j = int'(o_c_wr_col) + c;
          if (j < 32) begin
            if (o_c_wr_fmt == 1'b0) begin
              // INT32: word {i[4:0], j[4:0]}
              waddr = (int'(o_c_wr_row) << 5) | j;
              c_sram[waddr]        <= o_c_wr_data[32*c +: 32];
              c_wr_word_cnt[waddr] <= c_wr_word_cnt[waddr] + 1;
            end else begin
              // INT8: word {i[4:0], j[4:2]} -> địa chỉ word trong 32 word/hàng là j[4:2]
              int blane;
              waddr = (int'(o_c_wr_row) << 5) | (j >> 2);
              blane = j & 3;
              c_sram[waddr][8*blane +: 8] <= o_c_wr_data[8*c +: 8];
              c_wr_byte_cnt[waddr][blane] <= c_wr_byte_cnt[waddr][blane] + 1;
            end
          end
        end
      end
    end
  end
