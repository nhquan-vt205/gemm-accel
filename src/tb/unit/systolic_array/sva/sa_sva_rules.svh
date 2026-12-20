// =============================================================================
// sva/sa_sva_rules.svh — concurrent assertions and cover properties
// Included inside module sa_sva_checker
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Spec assertions (par 8-2); AS-01 is RTL-only, AS-03/AS-04 are internal to drain
  // ---------------------------------------------------------------------------

  // AS-02: A and B are read together
  p_as02_rd_en: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_a_rd_en == o_b_rd_en
  ) else sva_fail("AS-02", $sformatf("o_a_rd_en=%b o_b_rd_en=%b", o_a_rd_en, o_b_rd_en));

  // AS-05: i_matrix_dim stable while busy
  p_as05_dim_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_busy |-> $stable(i_matrix_dim)
  ) else sva_fail("AS-05", $sformatf("i_matrix_dim changed while busy: 0x%08x", i_matrix_dim));

  // AS-06: row segment inside the task
  p_as06_row_range: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_row_valid |-> ({3'b0, o_row_idx} < dim_m) && ({3'b0, o_row_col} < dim_n)
  ) else sva_fail("AS-06", $sformatf("o_row_idx=%0d o_row_col=%0d M=%0d N=%0d", o_row_idx, o_row_col, dim_m, dim_n));

  // AS-07: exactly one o_pe_done per accepted start
  p_as07_one_done: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_pe_done |-> (busy_m && done_cnt == 0)
  ) else sva_fail("AS-07", $sformatf("o_pe_done with busy=%b done_cnt=%0d", busy_m, done_cnt));

  // AS-08: o_pe_done = final delayed L_VPU + 1 cycles (no reset/clear in that window)
  p_as08_done_delay: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (clr_hist == '0) |-> (o_pe_done === final_hist[L_VPU])
  ) else sva_fail("AS-08", $sformatf("o_pe_done=%b final(t-%0d)=%b", o_pe_done, L_VPU + 1, final_hist[L_VPU]));

  // AS-09: DIM[31:24] = 0 on start
  p_as09_dim_top: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_pe_start |-> (i_matrix_dim[31:24] == 8'd0)
  ) else sva_fail("AS-09", $sformatf("i_matrix_dim[31:24]=0x%02x", i_matrix_dim[31:24]));

  // ---------------------------------------------------------------------------
  // 2. Black-box interface rules (BB-01..BB-06)
  // ---------------------------------------------------------------------------

  // BB-01: read address (par 3-2): same k, i0/j0 multiple of 8, inside the task
  p_bb01_rd_addr: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_a_rd_en |-> (o_a_rd_k == o_b_rd_k) && (o_a_rd_row[2:0] == 3'd0) && (o_b_rd_col[2:0] == 3'd0) &&
                  ({3'b0, o_a_rd_k} < dim_k) && ({3'b0, o_a_rd_row} < dim_m) && ({3'b0, o_b_rd_col} < dim_n)
  ) else sva_fail("BB-01", $sformatf("row=%0d col=%0d k(a/b)=%0d/%0d M/N/K=%0d/%0d/%0d",
                                     o_a_rd_row, o_b_rd_col, o_a_rd_k, o_b_rd_k, dim_m, dim_n, dim_k));

  // BB-02: row segment: j0 multiple of 8, mask[c] = (j0 + c < N)
  function automatic logic [P-1:0] mask_of(input logic [4:0] col, input logic [7:0] n);
    for (int c = 0; c < P; c++) mask_of[c] = (8'(col) + 8'(c)) < n;
  endfunction

  p_bb02_row_mask: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_row_valid |-> (o_row_col[2:0] == 3'd0) && (o_row_mask == mask_of(o_row_col, dim_n))
  ) else sva_fail("BB-02", $sformatf("o_row_col=%0d o_row_mask=%b N=%0d", o_row_col, o_row_mask, dim_n));

  // BB-03: reads, rows and done only while busy
  p_bb03_activity_busy: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (o_a_rd_en || o_row_valid || o_pe_done) |-> o_busy
  ) else sva_fail("BB-03", $sformatf("rd=%b row=%b done=%b with o_busy=0", o_a_rd_en, o_row_valid, o_pe_done));

  // BB-04: after i_soft_clr the array is idle and quiet (par 7-1)
  p_bb04_clr_quiet: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr |=> !(o_busy || o_a_rd_en || o_row_valid || o_pe_done)
  ) else sva_fail("BB-04", "activity in the cycle after i_soft_clr");

  // BB-05: o_busy follows start/done/clear (sec 5.6)
  p_bb05_busy: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_busy === busy_m
  ) else sva_fail("BB-05", $sformatf("o_busy=%b exp=%b", o_busy, busy_m));

  // BB-06: no X on control outputs; no X on qualified fields
  p_bb06_known_ctrl: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !$isunknown({o_busy, o_pe_done, o_row_valid, o_a_rd_en, o_b_rd_en})
  ) else sva_fail("BB-06", "X on a control output");

  p_bb06_known_row: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_row_valid |-> !$isunknown({o_row_idx, o_row_col, o_row_mask})
  ) else sva_fail("BB-06", "X on o_row_idx/col/mask while o_row_valid");

  p_bb06_known_rd: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_a_rd_en |-> !$isunknown({o_a_rd_row, o_a_rd_k, o_b_rd_k, o_b_rd_col})
  ) else sva_fail("BB-06", "X on read address while o_a_rd_en");

  // ---------------------------------------------------------------------------
  // 3. Cover properties
  // ---------------------------------------------------------------------------
  c_start_b2b:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en) start_acc && done_d1);
  c_spurious:   cover property (@(posedge clk) disable iff (!rst_n || !chk_en) i_pe_start && busy_m);
  c_start_clr:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en) i_pe_start && i_soft_clr && !busy_m);
  c_row_part:   cover property (@(posedge clk) disable iff (!rst_n || !chk_en) o_row_valid && (o_row_mask != '1));
  c_sclr_issue: cover property (@(posedge clk) disable iff (!rst_n || !chk_en) i_soft_clr && o_a_rd_en);
  c_sclr_done:  cover property (@(posedge clk) disable iff (!rst_n || !chk_en) i_soft_clr && o_pe_done);
