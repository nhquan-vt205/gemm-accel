// Data-driven testcase reader for Python-generated Register File stimulus (stim.txt, format v1).
// Generator: model/gen/gen_register_file_tc.py. Python chỉ chọn stimulus; giá trị kỳ vọng do mô hình mức giao dịch
// dưới đây (DESC_PTR, bản chụp, cờ STATUS) và model PERF suy từ port (env/rf_tb_model.svh) tính theo spec.
// Supported commands per line (blank lines and '#' comments ignored):
//   WR_PTR   <data_hex> <strb_hex> <aw_dly> <w_dly> <b_stall> <b_pre> <hi_hex> <lo>
//   WR_CTRL  <data_hex> <strb_hex> <aw_dly> <w_dly> <b_stall> <b_pre> <sr_cyc> <sr_rd>
//   WR_RO    <off_hex> <hi_hex> <data_hex> <strb_hex> <aw_dly> <w_dly> <b_stall> <b_pre>
//   RD       <off_hex> <hi_hex> <lo> <ar_dly> <r_stall> <r_pre>
//   PHASE    <ncyc> <bits_hex>                 (3 bit / chu kỳ, LSB trước: load, comp, store)
//   DONE     <err_addr_hex> <done_cnt_hex>     (chỉ khi đang bận)
//   ERR      <code> <err_addr_hex> <done_cnt_hex>
//   INPUTS   <err_addr_hex> <done_cnt_hex>
//   PERF_PRE <total_hex> <load_hex> <comp_hex> <store_hex>
//   RST      <low_cyc>                         (reset bất đồng bộ giữa hai giao dịch)
//   IDLE     <n>
// Địa chỉ = {hi[19:0], off[11:2], lo[1:0]}: spec chỉ giải mã addr[11:2].
// SEED=1 giữ lịch trong file. Seed khác dịch độ trễ trong cùng miền
// AW/W/AR 0..3 và B/R 0..6, giữ nguyên dữ liệu và chế độ ready sớm.
function automatic int sim_delay(input int base, input int limit);
  if (seed == 1) return base;
  return (base + rnd(limit + 1)) % (limit + 1);
endfunction

task automatic run_tc();
  int          fd, rc, row_num;
  string       path, line, op, act;
  logic [31:0] m_ptr, m_cfg;
  logic [3:0]  s_code;
  bit          s_busy, s_done, s_err;
  int          exp_starts, exp_soft;
  int          n_ops[string];

  m_ptr = 32'd0; m_cfg = 32'd0;
  s_busy = 1'b0; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;
  exp_starts = 0; exp_soft = 0;

  path = {tc_dir, "/stim.txt"};
  fd   = $fopen(path, "r");
  if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);

  quiet   = 1'b1;
  row_num = 0;
  while ($fgets(line, fd) != 0) begin
    row_num++;
    if (line.len() == 0 || line[0] == "#" || line[0] == "\n" || line[0] == "\r")
      continue;
    rc = $sscanf(line, "%s", op);
    if (rc != 1 || op.len() == 0 || op[0] == "#")
      continue;
    act = $sformatf("%s@%0d", op, row_num);
    if (n_ops.exists(op)) n_ops[op]++; else n_ops[op] = 1;

    if (op == "WR_PTR") begin
      logic [31:0] data, hi;
      logic [3:0]  strb;
      int          aw, w, bs, bp, lo;
      rc = $sscanf(line, "%s %h %h %d %d %d %d %h %d", op, data, strb, aw, w, bs, bp, hi, lo);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed WR_PTR at row %0d", row_num);
      aw = sim_delay(aw, 3);
      w  = sim_delay(w, 3);
      bs = sim_delay(bs, 6);
      axi_write({hi[19:0], R_DESC_PTR[11:2], 2'(lo)}, data, strb, aw, w, bs, 1'(bp));
      chk_bresp(act);
      for (int b = 0; b < 4; b++)
        if (strb[b]) m_ptr[8*b +: 8] = data[8*b +: 8];
      check_eq32(m_cfg, o_cfg_desc_ptr, act, "DESC_PTR write keeps snapshot", "o_cfg_desc_ptr");

    end else if (op == "WR_CTRL") begin
      logic [31:0] data;
      logic [3:0]  strb;
      int          aw, w, bs, bp, sr_cyc, sr_rd;
      rc = $sscanf(line, "%s %h %h %d %d %d %d %d %d", op, data, strb, aw, w, bs, bp, sr_cyc, sr_rd);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed WR_CTRL at row %0d", row_num);
      aw = sim_delay(aw, 3);
      w  = sim_delay(w, 3);
      bs = sim_delay(bs, 6);
      axi_write(R_CTRL, data, strb, aw, w, bs, 1'(bp));
      chk_bresp(act);
      if (strb[0] && data[1]) begin
        // SOFT_RESET (thắng START): FSM giả bận soft reset sr_cyc chu kỳ rồi phát i_soft_clr
        exp_soft++;
        i_soft_busy = 1'b1;
        repeat (sr_cyc) tick();
        if (sr_rd != 0) rd_is($sformatf("%s.soft_busy", act), R_STATUS, 32'h0000_0002);
        pulse_soft_clr();
        i_soft_busy = 1'b0;
        s_busy = 1'b0; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;
      end else if (strb[0] && data[2] && !s_busy) begin
        exp_starts++;
        m_cfg  = m_ptr;
        s_busy = 1'b1; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;
      end
      check_eq32(m_cfg, o_cfg_desc_ptr, act, $sformatf("ctrl=0x%08x strb=%b", data, strb), "o_cfg_desc_ptr");

    end else if (op == "WR_RO") begin
      // Ghi vào thanh ghi chỉ đọc / dự trữ / ngoài bản đồ: OKAY, không đổi gì (đọc lại ở các lệnh RD sau)
      logic [31:0] off, hi, data;
      logic [3:0]  strb;
      int          aw, w, bs, bp;
      rc = $sscanf(line, "%s %h %h %h %h %d %d %d %d", op, off, hi, data, strb, aw, w, bs, bp);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed WR_RO at row %0d", row_num);
      if (off[11:2] == R_CTRL[11:2] || off[11:2] == R_DESC_PTR[11:2])
        $fatal(1, "TEST FAILED: WR_RO targets a writable register at row %0d", row_num);
      aw = sim_delay(aw, 3);
      w  = sim_delay(w, 3);
      bs = sim_delay(bs, 6);
      axi_write({hi[19:0], off[11:2], 2'b00}, data, strb, aw, w, bs, 1'(bp));
      chk_bresp(act);

    end else if (op == "RD") begin
      logic [31:0] off, hi, expv;
      int          lo, ard, rs, rp;
      bit          cmp;
      rc = $sscanf(line, "%s %h %h %d %d %d %d", op, off, hi, lo, ard, rs, rp);
      if (rc != 7) $fatal(1, "TEST FAILED: malformed RD at row %0d", row_num);
      ard = sim_delay(ard, 3);
      rs  = sim_delay(rs, 6);
      cmp = 1'b1;
      case ({off[11:2], 2'b00})
        12'h004: expv = st(s_done, s_busy, s_err, s_code);
        12'h028: expv = HW_CONFIG;
        12'h02C: begin expv = m_total; cmp = !s_busy; end
        12'h030: begin expv = m_load;  cmp = !s_busy; end
        12'h034: begin expv = m_comp;  cmp = !s_busy; end
        12'h038: begin expv = m_store; cmp = !s_busy; end
        12'h040: expv = m_ptr;
        12'h044: expv = i_err_desc_addr;
        12'h048: expv = i_desc_done_cnt;
        default: expv = 32'd0;     // CTRL, dự trữ, ngoài bản đồ
      endcase
      if (cmp) rd_is_dly(act, {hi[19:0], off[11:2], 2'(lo)}, expv, ard, rs, 1'(rp));
      else     axi_read({hi[19:0], off[11:2], 2'(lo)}, ard, rs, 1'(rp));   // PERF đang đếm: chỉ giao thức

    end else if (op == "PHASE") begin
      int          ncyc;
      logic [31:0] bits;
      rc = $sscanf(line, "%s %d %h", op, ncyc, bits);
      if (rc != 3 || ncyc < 1 || ncyc > 10) $fatal(1, "TEST FAILED: malformed PHASE at row %0d", row_num);
      for (int i = 0; i < ncyc; i++) begin
        set_perf(bits[3*i], bits[3*i+1], bits[3*i+2]);
        tick();
      end
      set_perf(1'b0, 1'b0, 1'b0);

    end else if (op == "DONE" || op == "ERR") begin
      logic [31:0] ea, dc;
      int          code;
      if (op == "DONE") begin
        rc = $sscanf(line, "%s %h %h", op, ea, dc);
        code = 0;
        if (rc != 3) $fatal(1, "TEST FAILED: malformed DONE at row %0d", row_num);
      end else begin
        rc = $sscanf(line, "%s %d %h %h", op, code, ea, dc);
        if (rc != 4 || code < 1 || code > 15) $fatal(1, "TEST FAILED: malformed ERR at row %0d", row_num);
      end
      if (!s_busy) $fatal(1, "TEST FAILED: %s while idle at row %0d (generator bug)", op, row_num);
      i_err_desc_addr = ea;
      i_desc_done_cnt = dc;
      if (op == "DONE") begin
        pulse_done();
        s_done = 1'b1;
      end else begin
        pulse_err(4'(code));
        s_err  = 1'b1;
        s_code = 4'(code);
      end
      s_busy = 1'b0;

    end else if (op == "INPUTS") begin
      logic [31:0] ea, dc;
      rc = $sscanf(line, "%s %h %h", op, ea, dc);
      if (rc != 3) $fatal(1, "TEST FAILED: malformed INPUTS at row %0d", row_num);
      i_err_desc_addr = ea;
      i_desc_done_cnt = dc;

    end else if (op == "PERF_PRE") begin
      logic [31:0] t, l, c, s;
      rc = $sscanf(line, "%s %h %h %h %h", op, t, l, c, s);
      if (rc != 5) $fatal(1, "TEST FAILED: malformed PERF_PRE at row %0d", row_num);
      perf_preload(t, l, c, s);

    end else if (op == "RST") begin
      int low;
      rc = $sscanf(line, "%s %d", op, low);
      if (rc != 2 || low < 1) $fatal(1, "TEST FAILED: malformed RST at row %0d", row_num);
      assert_reset();
      // reset bất đồng bộ: output về 0 ngay, chưa cần cạnh clock
      check_eq32(32'd0, o_cfg_desc_ptr, act, "async", "o_cfg_desc_ptr");
      check_eq32(32'd0, {30'd0, o_start_pulse, o_soft_req}, act, "async", "{o_start_pulse,o_soft_req}");
      repeat (low) tick();
      release_reset();
      m_ptr = 32'd0; m_cfg = 32'd0;
      s_busy = 1'b0; s_done = 1'b0; s_err = 1'b0; s_code = 4'd0;

    end else if (op == "IDLE") begin
      int n;
      rc = $sscanf(line, "%s %d", op, n);
      if (rc != 2) $fatal(1, "TEST FAILED: malformed IDLE at row %0d", row_num);
      repeat (n) tick();

    end else begin
      $fatal(1, "TEST FAILED: unknown op '%s' at row %0d", op, row_num);
    end
  end
  $fclose(fd);
  if (n_ops.num() == 0) $fatal(1, "TEST FAILED: no stimulus commands in %s", path);
  quiet = 1'b0;

  // ---- kết thúc: về trạng thái rảnh rồi đọc lại toàn bộ thanh ghi
  if (s_busy) begin
    pulse_done();
    s_done = 1'b1; s_busy = 1'b0;
  end
  rd_is("final", R_STATUS,   st(s_done, 1'b0, s_err, s_code));
  rd_is("final", R_CTRL,     32'd0);
  rd_is("final", R_DESC_PTR, m_ptr);
  rd_is("final", R_HW_CFG,   HW_CONFIG);
  rd_is("final", R_PERF_TOT, m_total);
  rd_is("final", R_PERF_LD,  m_load);
  rd_is("final", R_PERF_CMP, m_comp);
  rd_is("final", R_PERF_ST,  m_store);
  rd_is("final", R_ERR_ADDR, i_err_desc_addr);
  rd_is("final", R_DONE_CNT, i_desc_done_cnt);
  check_eq32(m_cfg, o_cfg_desc_ptr, "final", "", "o_cfg_desc_ptr");
  check_eq_int(exp_starts, n_start, "final", "accepted START", "o_start_pulse count");
  check_eq_int(exp_soft,   n_soft,  "final", "SOFT_RESET",     "o_soft_req count");
  foreach (n_ops[k]) $display("[STIM] %-8s x %0d", k, n_ops[k]);
endtask
