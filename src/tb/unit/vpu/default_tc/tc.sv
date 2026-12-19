// Data-driven testcase reader for Python-generated VPU stimulus (stim.txt, format v1).
// Supported commands per line (blank lines and '#' comments ignored):
//   JOB          <post> <relu> <m0_hex> <sh> <M> <N> <K> <sched> <extreme> <dseed_hex>
//   HALFWAY_JOB  <relu> <sh> <m0_hex> <mask_hex> <col> <count> <dseed_hex>
//   SOFT_CLR_MID <post> <relu> <m0_hex> <sh> <pre_segs> <with_vld> <dseed_hex>
//   RST_MID      <post> <relu> <m0_hex> <sh> <pre_segs> <dseed_hex>
task automatic run_tc();
  int    fd, rc, row_num;
  string path, line, op;

  apply_reset(3, 1'b1);
  path = {tc_dir, "/stim.txt"};
  fd   = $fopen(path, "r");
  if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);

  row_num = 0;
  while ($fgets(line, fd) != 0) begin
    row_num++;
    if (line.len() == 0 || line[0] == "#" || line[0] == "\n" || line[0] == "\r")
      continue;
    rc = $sscanf(line, "%s", op);
    if (rc != 1 || op.len() == 0 || op[0] == "#")
      continue;

    if (op == "JOB") begin
      int       post, relu, sh, m_dim, n_dim, k_dim, sched, extreme;
      logic [31:0] m0, dseed;
      vpu_cfg_t cfg;
      rc = $sscanf(line, "%s %d %d %h %d %d %d %d %d %d %h",
                   op, post, relu, m0, sh, m_dim, n_dim, k_dim, sched, extreme, dseed);
      if (rc != 11) $fatal(1, "TEST FAILED: malformed JOB at row %0d", row_num);
      cfg.post_en = 1'(post);
      cfg.relu_en = 1'(relu);
      cfg.m0      = m0;
      cfg.sh      = 5'(sh);
      run_matrix_job_and_check(m_dim, n_dim, k_dim, cfg, sched, dseed,
                               $sformatf("RND_JOB_%0d", row_num), 1'(extreme));

    end else if (op == "HALFWAY_JOB") begin
      // Kiểm làm tròn nửa lên và lân cận prod +/- 1 với M0 = 2^(sh) hoặc giá trị biên
      int          relu, sh, col, cnt, issue_cyc;
      logic [31:0] m0, dseed;
      logic [7:0]  mask;
      vpu_cfg_t    cfg;
      rc = $sscanf(line, "%s %d %d %h %h %d %d %h",
                   op, relu, sh, m0, mask, col, cnt, dseed);
      if (rc != 8) $fatal(1, "TEST FAILED: malformed HALFWAY_JOB at row %0d", row_num);
      cfg.post_en = 1'b1;
      cfg.relu_en = 1'(relu);
      cfg.m0      = m0;
      cfg.sh      = 5'(sh);

      c_sram_clear(C_SENTINEL);
      clear_vpu_logs();
      bias_clear_all(BIAS_POISON);
      for (int c = 0; c < P; c++) begin
        if (mask[c]) begin
          logic [31:0] bv;
          bv = gen_val_from_seed(dseed ^ 32'hFACE_0001, 0, c, 1'b1);
          bias_set(col + c, bv);
        end
      end
      set_cfg(cfg);

      for (int s = 0; s < cnt; s++) begin
        logic [32*P-1:0] rdata;
        for (int c = 0; c < P; c++) begin
          if (mask[c]) begin
            logic signed [31:0] target_acc;
            logic signed [31:0] c_val;
            // Ép xen kẽ acc biên và acc tạo giá trị gần nửa
            case ((s + c) % 8)
              0: target_acc = -32'sd2147483648;
              1: target_acc =  32'sd2147483647;
              2: target_acc = -32'sd1;
              3: target_acc =  32'sd1;
              4: target_acc =  32'sd0;
              5: target_acc =  $signed(32'd1 << 30);
              6: target_acc = -$signed(32'd1 << 30);
              default: target_acc = $signed(gen_val_from_seed(dseed, s, c, 1'b1));
            endcase
            c_val = target_acc - $signed(bias_mem[col + c]);
            rdata[32*c +: 32] = c_val;
          end else begin
            rdata[32*c +: 32] = 32'hDEAD_0000 | prng_next();
          end
        end
        if ((prng_next() % 100) < 30)
          drive_idle_cycles(1 + int'(prng_next() % 3));
        drive_segment(5'(s % 32), 5'(col), mask, rdata, issue_cyc);
      end
      finish_stream(1);
      check_segment_logs(cfg, $sformatf("RND_HALF_%0d", row_num));

    end else if (op == "SOFT_CLR_MID") begin
      int          post, relu, sh, pre_segs, with_vld, issue_cyc, wr_before, wr_after;
      logic [31:0] m0, dseed;
      vpu_cfg_t    cfg;
      rc = $sscanf(line, "%s %d %d %h %d %d %d %h",
                   op, post, relu, m0, sh, pre_segs, with_vld, dseed);
      if (rc != 8) $fatal(1, "TEST FAILED: malformed SOFT_CLR_MID at row %0d", row_num);
      cfg.post_en = 1'(post);
      cfg.relu_en = 1'(relu);
      cfg.m0      = m0;
      cfg.sh      = 5'(sh);

      c_sram_clear(C_SENTINEL);
      clear_vpu_logs();
      bias_clear_all(32'd0);
      for (int j = 0; j < 8; j++) bias_set(j, gen_val_from_seed(dseed, 0, j, 1'b0));
      set_cfg(cfg);

      for (int s = 0; s < pre_segs; s++) begin
        logic [32*P-1:0] rdata;
        for (int c = 0; c < P; c++) rdata[32*c +: 32] = gen_val_from_seed(dseed, s, c, 1'b0);
        drive_segment(5'(s % 32), 5'd0, 8'hFF, rdata, issue_cyc, 1'b0);
      end
      pulse_soft_clr($sformatf("RND_SCLR_%0d", row_num), 1'(with_vld), 5'd7, 5'd0, 8'hFF, '0);
      wr_before = wr_log.size();
      drive_idle_cycles(LAT + 2);
      wr_after  = wr_log.size();
      check_eq_int(wr_before, wr_after, $sformatf("RND_SCLR_FLUSH_%0d", row_num),
                   $sformatf("pre=%0d with_vld=%0d", pre_segs, with_vld), "post_sclr_wr_cnt");

    end else if (op == "RST_MID") begin
      int          post, relu, sh, pre_segs, issue_cyc;
      logic [31:0] m0, dseed;
      vpu_cfg_t    cfg;
      rc = $sscanf(line, "%s %d %d %h %d %d %h",
                   op, post, relu, m0, sh, pre_segs, dseed);
      if (rc != 7) $fatal(1, "TEST FAILED: malformed RST_MID at row %0d", row_num);
      cfg.post_en = 1'(post);
      cfg.relu_en = 1'(relu);
      cfg.m0      = m0;
      cfg.sh      = 5'(sh);

      clear_vpu_logs();
      bias_clear_all(32'd0);
      for (int j = 0; j < 8; j++) bias_set(j, 32'(j * 17));
      set_cfg(cfg);

      for (int s = 0; s < pre_segs; s++) begin
        logic [32*P-1:0] rdata;
        for (int c = 0; c < P; c++) rdata[32*c +: 32] = gen_val_from_seed(dseed, s, c, 1'b0);
        drive_segment(5'(s % 32), 5'd0, 8'hFF, rdata, issue_cyc, 1'b0);
      end
      apply_reset(2, 1'b1);
      clear_vpu_logs();
      drive_idle_cycles(LAT + 1);
      check_eq_int(0, wr_log.size(), $sformatf("RND_RST_FLUSH_%0d", row_num),
                   $sformatf("pre=%0d", pre_segs), "post_rst_wr_cnt");

    end else begin
      $fatal(1, "TEST FAILED: unknown op '%s' at row %0d", op, row_num);
    end
  end

  $fclose(fd);
endtask
