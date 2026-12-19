// TC_RF_018: ngẫu nhiên có ràng buộc (PRNG theo SEED). Chuỗi thao tác tuần tự: ghi DESC_PTR, ghi CTRL, đọc thanh ghi
// bất kỳ, sự kiện FSM giả (pha, done, err, soft reset), đổi ERR_DESC_ADDR/DESC_DONE_CNT, khoảng nghỉ.
// AW/W lệch 0..3, bready/rready trễ 0..6 hoặc lên trước, wstrb ngẫu nhiên, địa chỉ có bit [31:12] và [1:0] ngẫu nhiên.
// Mô hình mức giao dịch giữ DESC_PTR/bản chụp/cờ trạng thái; PERF so với model suy từ port khi rảnh.
// Checker black-box kiểm AS/BB mọi chu kỳ. Phân bố: ghi CTRL phần lớn là START và đọc ưu tiên STATUS, để các tác vụ
// sống đến lúc có done/err và các cờ STATUS được đọc ra (xem dòng [COV] cuối log).
task automatic run_tc();
  logic [31:0] offs [14];
  logic [31:0] m_ptr, m_cfg;
  logic [31:0] data, addr, expv;
  logic [3:0]  strb;
  logic [3:0]  s_code;
  bit          s_busy, s_done, s_err;
  int unsigned op, sel, k, hi, lo;
  string       act;

  offs = '{32'h00, 32'h04, 32'h08, 32'h24, 32'h28, 32'h2C, 32'h30, 32'h34, 32'h38, 32'h3C,
           32'h40, 32'h44, 32'h48, 32'h800};
  m_ptr = 32'd0; m_cfg = 32'd0;
  s_busy = 1'b0; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;

  quiet = 1'b1;
  for (int n = 0; n < 150; n++) begin
    op  = rnd(100);
    act = $sformatf("op%0d", n);

    if (op < 15) begin
      // ---- ghi DESC_PTR
      data = 32'(rnd(32'hFFFF_FFFF)) ^ (32'(rnd(32'hFFFF_FFFF)) << 7);
      strb = 4'(rnd(16));
      axi_write(R_DESC_PTR, data, strb, int'(rnd(4)), int'(rnd(4)), int'(rnd(7)), 1'(rnd(2)));
      for (int b = 0; b < 4; b++)
        if (strb[b]) m_ptr[8*b +: 8] = data[8*b +: 8];

    end else if (op < 35) begin
      // ---- ghi CTRL: 50% START, 10% SOFT_RESET, 5% cả hai (SOFT_RESET thắng), 10% 0,
      //      25% bit dự trữ ngẫu nhiên (có thể kèm START, không kèm SOFT_RESET)
      sel = rnd(20);
      if (sel < 10)      data = 32'h0000_0004;
      else if (sel < 12) data = 32'h0000_0002;
      else if (sel < 13) data = 32'h0000_0006;
      else if (sel < 15) data = 32'h0000_0000;
      else               data = 32'(rnd(32'hFFFF_FFFF)) & ~32'h0000_0002;
      strb = (rnd(4) == 0) ? 4'(rnd(16)) : 4'hF;
      axi_write(R_CTRL, data, strb, int'(rnd(4)), int'(rnd(4)), int'(rnd(7)), 1'(rnd(2)));
      if (strb[0]) begin
        if (data[1]) begin
          // SOFT_RESET: FSM giả thực hiện soft reset
          i_soft_busy = 1'b1;
          repeat (1 + int'(rnd(4))) tick();
          pulse_soft_clr();
          i_soft_busy = 1'b0;
          s_busy = 1'b0; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;
        end else if (data[2] && !s_busy) begin
          m_cfg = m_ptr;
          s_busy = 1'b1; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;
        end
      end

    end else if (op < 60) begin
      // ---- đọc một thanh ghi (địa chỉ có bit [31:12] và [1:0] ngẫu nhiên); 40% là STATUS
      sel  = (rnd(5) < 2) ? 1 : rnd(14);
      hi   = rnd(1 << 20);
      lo   = rnd(4);
      addr = {hi[19:0], offs[sel][11:2], lo[1:0]};
      case (offs[sel])
        32'h04:  expv = i_soft_busy ? 32'h0000_0002 : st(s_done, s_busy, s_err, s_code);
        32'h28:  expv = HW_CONFIG;
        32'h2C:  expv = m_total;
        32'h30:  expv = m_load;
        32'h34:  expv = m_comp;
        32'h38:  expv = m_store;
        32'h40:  expv = m_ptr;
        32'h44:  expv = i_err_desc_addr;
        32'h48:  expv = i_desc_done_cnt;
        default: expv = 32'd0;
      endcase
      if (offs[sel] >= 32'h2C && offs[sel] <= 32'h38 && s_busy) begin
        // PERF đang đếm: chỉ đọc (monitor kiểm giao thức), không so giá trị
        axi_read(addr, int'(rnd(4)), int'(rnd(7)), 1'(rnd(2)));
      end else begin
        rd_is_dly(act, addr, expv, int'(rnd(4)), int'(rnd(7)), 1'(rnd(2)));
      end

    end else if (op < 85) begin
      // ---- sự kiện FSM giả
      if (s_busy) begin
        k = rnd(6);
        for (int i = 0; i < k; i++) begin
          set_perf(1'(rnd(2)), 1'(rnd(2)), 1'(rnd(2)));
          tick();
        end
        set_perf(1'b0, 1'b0, 1'b0);
        i_err_desc_addr = 32'(rnd(32'hFFFF_FFFF));
        i_desc_done_cnt = 32'(rnd(32));
        if (rnd(3) == 0) begin
          s_code = 4'(1 + rnd(4));
          pulse_err(s_code);
          s_err = 1'b1; s_busy = 1'b0;
        end else begin
          pulse_done();
          s_done = 1'b1; s_busy = 1'b0;
        end
      end else begin
        set_perf(1'(rnd(2)), 1'(rnd(2)), 1'(rnd(2)));   // khi rảnh các tín hiệu pha không được đếm
        tick();
        set_perf(1'b0, 1'b0, 1'b0);
      end

    end else if (op < 92) begin
      // ---- đổi giá trị cổng vào ERR_DESC_ADDR / DESC_DONE_CNT
      i_err_desc_addr = 32'(rnd(32'hFFFF_FFFF));
      i_desc_done_cnt = 32'(rnd(1000));

    end else begin
      // ---- khoảng nghỉ
      repeat (int'(rnd(5))) tick();
    end
  end
  quiet = 1'b0;

  // ---- kết thúc: về trạng thái rảnh rồi đọc lại toàn bộ thanh ghi
  if (s_busy) begin
    pulse_done();
    s_done = 1'b1; s_busy = 1'b0;
  end
  rd_is("final", R_STATUS,   st(s_done, 1'b0, s_err, s_code));
  rd_is("final", R_DESC_PTR, m_ptr);
  rd_is("final", R_HW_CFG,   HW_CONFIG);
  rd_is("final", R_PERF_TOT, m_total);
  rd_is("final", R_PERF_LD,  m_load);
  rd_is("final", R_PERF_CMP, m_comp);
  rd_is("final", R_PERF_ST,  m_store);
  rd_is("final", R_ERR_ADDR, i_err_desc_addr);
  rd_is("final", R_DONE_CNT, i_desc_done_cnt);
  check_eq32(m_cfg, o_cfg_desc_ptr, "final", "", "o_cfg_desc_ptr");
endtask
