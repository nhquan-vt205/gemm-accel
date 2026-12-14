// Data-driven testcase reader for Python-generated DMA stimulus (stim.txt, format v2).
// Supported commands per line (blank lines and '#' comments ignored):
//   RD       <dst> <base_hex> <rows> <rwords> <stride> <bank> <seed_hex> <profile>
//   WR       <fmt> <base_hex> <rows> <rwords> <stride> <bank> <seed_hex> <profile>
//   RD_ERR   <dst> <base_hex> <rows> <rwords> <stride> <bank> <etype> <bidx> <param> <seed_hex>
//   WR_ERR   <fmt> <base_hex> <rows> <rwords> <stride> <bank> <bidx> <resp> <seed_hex>
//   RD_ABT   <dst> <base_hex> <rows> <rwords> <stride> <bank> <ab_cyc> <pulse> <seed_hex>
//   WR_ABT   <fmt> <base_hex> <rows> <rwords> <stride> <bank> <ab_cyc> <pulse> <seed_hex>
//   CONC     <dst> <rbase_hex> <rrows> <rrw> <rst> <rbk> <fmt> <wbase_hex> <wrows> <wrw> <wst> <wbk> <seed_hex> <profile>
//   INV      <ch:0=RD,1=WR> <base_hex> <rows> <rwords> <stride>
//   SOFT_CLR
task automatic run_tc();
  int    fd, rc, row_num;
  string path, line, op;

  apply_reset(3, 1'b0);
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

    if (op == "RD") begin
      int dst, rows, rwords, stride, bank, prof;
      logic [31:0] base, dseed;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %h %d",
                   op, dst, base, rows, rwords, stride, bank, dseed, prof);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed RD at row %0d", row_num);
      clear_faults();
      set_axi_profile(prof);
      run_rd_and_check(2'(dst), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), dseed,
                       $sformatf("RND_RD_%0d", row_num));

    end else if (op == "WR") begin
      int fmt, rows, rwords, stride, bank, prof;
      logic [31:0] base, dseed;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %h %d",
                   op, fmt, base, rows, rwords, stride, bank, dseed, prof);
      if (rc != 9) $fatal(1, "TEST FAILED: malformed WR at row %0d", row_num);
      clear_faults();
      set_axi_profile(prof);
      run_wr_and_check(1'(fmt), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), dseed,
                       $sformatf("RND_WR_%0d", row_num));

    end else if (op == "RD_ERR") begin
      int dst, rows, rwords, stride, bank, etype, bidx, param;
      logic [31:0] base, dseed;
      int sc, fc;
      bit gd, ge;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %d %d %d %h",
                   op, dst, base, rows, rwords, stride, bank, etype, bidx, param, dseed);
      if (rc != 11) $fatal(1, "TEST FAILED: malformed RD_ERR at row %0d", row_num);
      clear_faults();
      set_axi_profile(1);
      if (etype == 1)      set_rd_rresp_fault(bidx, param, 2'b10);
      else if (etype == 2) set_rd_rlast_fault(bidx, param);
      else if (etype == 3) set_rd_rlast_fault(bidx, param);
      else $fatal(1, "TEST FAILED: unknown RD_ERR etype=%0d at row %0d", etype, row_num);
      clear_rd_logs();
      issue_rd_cmd(2'(dst), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), sc);
      wait_rd_finish(gd, ge, fc);
      check_cond(!gd && ge, $sformatf("RND_RD_ERR_%0d", row_num),
                 $sformatf("etype=%0d bidx=%0d param=%0d", etype, bidx, param),
                 $sformatf("done/err exp=0/1 act=%b/%b ar_cnt=%0d", gd, ge, ar_log.size()));
      check_eq_int(bidx + 1, ar_log.size(), $sformatf("RND_RD_ERR_%0d:AR", row_num),
                   $sformatf("bidx=%0d", bidx), "ar_cnt");
      clear_faults();

    end else if (op == "WR_ERR") begin
      int fmt, rows, rwords, stride, bank, bidx, resp;
      logic [31:0] base, dseed;
      int sc, fc;
      bit gd, ge;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %d %d %h",
                   op, fmt, base, rows, rwords, stride, bank, bidx, resp, dseed);
      if (rc != 10) $fatal(1, "TEST FAILED: malformed WR_ERR at row %0d", row_num);
      clear_faults();
      set_axi_profile(1);
      set_wr_bresp_fault(bidx, 2'(resp));
      clear_wr_logs();
      issue_wr_cmd(1'(fmt), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), sc);
      wait_wr_finish(gd, ge, fc);
      check_cond(!gd && ge, $sformatf("RND_WR_ERR_%0d", row_num),
                 $sformatf("bidx=%0d resp=%0d", bidx, resp),
                 $sformatf("done/err exp=0/1 act=%b/%b aw_cnt=%0d", gd, ge, aw_log.size()));
      check_eq_int(bidx + 1, aw_log.size(), $sformatf("RND_WR_ERR_%0d:AW", row_num),
                   $sformatf("bidx=%0d", bidx), "aw_cnt");
      clear_faults();

    end else if (op == "RD_ABT") begin
      int dst, rows, rwords, stride, bank, ab_cyc, pulse;
      logic [31:0] base, dseed;
      int sc, fc;
      bit gd, ge;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %d %d %h",
                   op, dst, base, rows, rwords, stride, bank, ab_cyc, pulse, dseed);
      if (rc != 10) $fatal(1, "TEST FAILED: malformed RD_ABT at row %0d", row_num);
      clear_faults();
      set_axi_profile(1);
      clear_rd_logs();
      issue_rd_cmd(2'(dst), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), sc);
      fork
        begin
          step_cycles(ab_cyc);
          @(negedge clk); #1;
          if (o_rd_busy) begin
            i_rd_abort = 1'b1;
            if (pulse != 0) begin
              @(posedge clk);
              @(negedge clk); #1;
              i_rd_abort = 1'b0;
            end
          end
        end
        begin
          wait_rd_finish(gd, ge, fc);
        end
      join
      @(negedge clk); #1;
      i_rd_abort = 1'b0;
      check_cond(gd && !ge, $sformatf("RND_RD_ABT_%0d", row_num),
                 $sformatf("ab_cyc=%0d pulse=%0d", ab_cyc, pulse),
                 $sformatf("done/err exp=1/0 act=%b/%b ar_cnt=%0d", gd, ge, ar_log.size()));

    end else if (op == "WR_ABT") begin
      int fmt, rows, rwords, stride, bank, ab_cyc, pulse;
      logic [31:0] base, dseed;
      int sc, fc;
      bit gd, ge;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %d %d %h",
                   op, fmt, base, rows, rwords, stride, bank, ab_cyc, pulse, dseed);
      if (rc != 10) $fatal(1, "TEST FAILED: malformed WR_ABT at row %0d", row_num);
      clear_faults();
      set_axi_profile(1);
      clear_wr_logs();
      issue_wr_cmd(1'(fmt), base, 6'(rows), 6'(rwords), 16'(stride), 1'(bank), sc);
      fork
        begin
          step_cycles(ab_cyc);
          @(negedge clk); #1;
          if (o_wr_busy) begin
            i_wr_abort = 1'b1;
            if (pulse != 0) begin
              @(posedge clk);
              @(negedge clk); #1;
              i_wr_abort = 1'b0;
            end
          end
        end
        begin
          wait_wr_finish(gd, ge, fc);
        end
      join
      @(negedge clk); #1;
      i_wr_abort = 1'b0;
      check_cond(gd && !ge, $sformatf("RND_WR_ABT_%0d", row_num),
                 $sformatf("ab_cyc=%0d pulse=%0d", ab_cyc, pulse),
                 $sformatf("done/err exp=1/0 act=%b/%b aw_cnt=%0d", gd, ge, aw_log.size()));

    end else if (op == "CONC") begin
      int dst, rrows, rrw, rst, rbk, fmt, wrows, wrw, wst, wbk, prof;
      logic [31:0] rbase, wbase, dseed;
      rc = $sscanf(line, "%s %d %h %d %d %d %d %d %h %d %d %d %d %h %d",
                   op, dst, rbase, rrows, rrw, rst, rbk, fmt, wbase, wrows, wrw, wst, wbk, dseed, prof);
      if (rc != 15) $fatal(1, "TEST FAILED: malformed CONC at row %0d", row_num);
      clear_faults();
      set_axi_profile(prof);
      fork
        run_rd_and_check(2'(dst), rbase, 6'(rrows), 6'(rrw), 16'(rst), 1'(rbk), dseed,
                         $sformatf("RND_CONC_RD_%0d", row_num));
        run_wr_and_check(1'(fmt), wbase, 6'(wrows), 6'(wrw), 16'(wst), 1'(wbk), dseed ^ 32'h5A5A_A5A5,
                         $sformatf("RND_CONC_WR_%0d", row_num));
      join

    end else if (op == "INV") begin
      int ch, rows, rwords, stride;
      logic [31:0] base;
      int sc, fc;
      bit gd, ge;
      rc = $sscanf(line, "%s %d %h %d %d %d", op, ch, base, rows, rwords, stride);
      if (rc != 6) $fatal(1, "TEST FAILED: malformed INV at row %0d", row_num);
      clear_faults();
      if (ch == 0) begin
        clear_rd_logs();
        issue_rd_cmd(DST_A, base, 6'(rows), 6'(rwords), 16'(stride), 1'b0, sc);
        wait_rd_finish(gd, ge, fc, 20);
        check_cond(!gd && ge && (fc - sc == 1) && (ar_log.size() == 0),
                   $sformatf("RND_INV_RD_%0d", row_num),
                   $sformatf("base=0x%08x %0dx%0d st=%0d", base, rows, rwords, stride),
                   $sformatf("done/err=%b/%b rel=%0d ar=%0d", gd, ge, fc - sc, ar_log.size()));
      end else begin
        clear_wr_logs();
        issue_wr_cmd(FMT_INT32, base, 6'(rows), 6'(rwords), 16'(stride), 1'b0, sc);
        wait_wr_finish(gd, ge, fc, 20);
        check_cond(!gd && ge && (fc - sc == 1) && (aw_log.size() == 0),
                   $sformatf("RND_INV_WR_%0d", row_num),
                   $sformatf("base=0x%08x %0dx%0d st=%0d", base, rows, rwords, stride),
                   $sformatf("done/err=%b/%b rel=%0d aw=%0d", gd, ge, fc - sc, aw_log.size()));
      end

    end else if (op == "SOFT_CLR") begin
      pulse_soft_clr($sformatf("RND_CLR_%0d", row_num));

    end else begin
      $fatal(1, "TEST FAILED: unknown op '%s' at row %0d", op, row_num);
    end
  end

  $fclose(fd);
endtask
