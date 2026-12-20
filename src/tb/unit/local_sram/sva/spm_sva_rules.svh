// =============================================================================
// sva/spm_sva_rules.svh — concurrent assertions and cover properties
// Included inside module spm_sva_checker
//
// AS-01, AS-03, AS-04, AS-06 and BB-02 check the stimulus (spec rules for the users
// of the SRAM); AS-02 checks the stimulus against its xc label; AS-05, BB-01 and
// BB-03 check the DUT.
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Spec assertions (sec 8 "Assertion bắt buộc")
  // ---------------------------------------------------------------------------

  // AS-01: valid DMA write buffer, address inside the buffer
  p_as01_dw_range: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    i_dw_valid |-> (i_dw_buf != 2'd3) && (i_dw_addr < ((i_dw_buf == 2'd2) ? 10'd32 : 10'd256))
  ) else sva_fail("AS-01", $sformatf("i_dw_buf=%0d i_dw_addr=%0d", i_dw_buf, i_dw_addr));

  // AS-02: DMA and compute never share a bank / sub-bank while COMPUTE, except
  // in the cycles the stimulus marks as intended conflicts (D-12 test)
  p_as02_conflict: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_comp_active && (conflict_bank || conflict_sub)) == xc
  ) else sva_fail("AS-02", $sformatf("conflict bank=%b sub=%b active=%b xc=%b",
                                     conflict_bank, conflict_sub, i_comp_active, xc));

  // AS-03: compute-side access only while COMPUTE
  p_as03_comp_active: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_a_rd_en || i_b_rd_en || i_bias_rd_en || i_c_wr_en) |-> i_comp_active
  ) else sva_fail("AS-03", $sformatf("a=%b b=%b bias=%b c=%b with i_comp_active=0",
                                     i_a_rd_en, i_b_rd_en, i_bias_rd_en, i_c_wr_en));

  // AS-04: vector start row / column multiple of 8
  p_as04_align: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (!i_a_rd_en    || i_a_rd_row[2:0] == 3'd0)    && (!i_b_rd_en || i_b_rd_col[2:0] == 3'd0) &&
    (!i_bias_rd_en || i_bias_rd_col[2:0] == 3'd0) && (!i_c_wr_en || i_c_wr_col[2:0] == 3'd0)
  ) else sva_fail("AS-04", $sformatf("a_row=%0d b_col=%0d bias_col=%0d c_col=%0d",
                                     i_a_rd_row, i_b_rd_col, i_bias_rd_col, i_c_wr_col));

  // AS-05: always ready; o_dr_rvalid = accepted read of the previous cycle
  p_as05_ready: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_dw_ready && o_dr_ready
  ) else sva_fail("AS-05", $sformatf("o_dw_ready=%b o_dr_ready=%b", o_dw_ready, o_dr_ready));

  p_as05_rvalid: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    o_dr_rvalid == rd_acc_d1
  ) else sva_fail("AS-05", $sformatf("o_dr_rvalid=%b exp=%b", o_dr_rvalid, rd_acc_d1));

  // AS-06: INT8 row write carries zero upper data
  p_as06_int8_upper: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_c_wr_en && i_c_wr_fmt) |-> (i_c_wr_data[255:64] == '0)
  ) else sva_fail("AS-06", "i_c_wr_data[255:64] != 0 with i_c_wr_fmt=1");

  // ---------------------------------------------------------------------------
  // 2. Black-box rules (BB-01 ... BB-03)
  // ---------------------------------------------------------------------------

  // BB-01: no X on the handshake outputs
  p_bb01_known: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    !$isunknown({o_dw_ready, o_dr_ready, o_dr_rvalid})
  ) else sva_fail("BB-01", $sformatf("o_dw_ready=%b o_dr_ready=%b o_dr_rvalid=%b",
                                     o_dw_ready, o_dr_ready, o_dr_rvalid));

  // BB-02: compute banks held while COMPUTE (spec table 3-1)
  p_bb02_bank_stable: assert property (
    @(posedge clk) disable iff (!rst_n || !chk_en)
    (i_comp_active && act_d1) |->
      ({i_comp_bank_a, i_comp_bank_b, i_comp_bank_bias, i_comp_bank_c} == cb_d1)
  ) else sva_fail("BB-02", "compute bank changed while i_comp_active");

  // BB-03: o_dr_rvalid = 0 during reset (asynchronous clear, sec 8)
  always @(posedge clk) begin
    if (chk_en && !rst_n && o_dr_rvalid !== 1'b0)
      sva_fail("BB-03", $sformatf("o_dr_rvalid=%b during reset", o_dr_rvalid));
  end

  // ---------------------------------------------------------------------------
  // 3. Cover properties
  // ---------------------------------------------------------------------------
  c_all6: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_dw_valid && i_dr_valid && i_a_rd_en && i_b_rd_en && i_bias_rd_en && i_c_wr_en);
  c_xc_sub: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_comp_active && conflict_sub);
  c_clr_rd: cover property (@(posedge clk) disable iff (!rst_n || !chk_en)
    i_soft_clr && i_dr_valid);
