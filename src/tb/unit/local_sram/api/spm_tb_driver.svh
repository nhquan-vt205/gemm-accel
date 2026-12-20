// =============================================================================
// api/spm_tb_driver.svh — reset, idle and the per-cycle stimulus player
// Included inside module tb_gemm_local_sram
//
// Every task starts and ends at a falling edge (drivers change inputs there).
// =============================================================================

  int sb_line = -1;                     // stimulus cycle checked at the next rising edge

  task automatic step_idle(input int n);
    repeat (n) @(negedge clk);
  endtask

  // all DUT inputs to their idle value (banks keep their value, rst_n unchanged)
  task automatic drive_idle();
    i_soft_clr   = 1'b0;
    i_dw_valid   = 1'b0;
    i_dr_valid   = 1'b0;
    i_comp_active = 1'b0;
    i_a_rd_en    = 1'b0;
    i_b_rd_en    = 1'b0;
    i_bias_rd_en = 1'b0;
    i_c_wr_en    = 1'b0;
    stim_xc      = 1'b0;
  endtask

  // ---------------------------------------------------------------------------
  // Power-on / standalone reset (not part of stim.txt)
  // ---------------------------------------------------------------------------
  task automatic apply_reset(input int hold_cycles = 3);
    @(negedge clk);
    proto_chk_en = 1'b0;
    drive_idle();
    rst_n = 1'b0;
    repeat (hold_cycles) @(posedge clk);
    @(negedge clk);
    rst_n        = 1'b1;
    proto_chk_en = 1'b1;
  endtask

  // ---------------------------------------------------------------------------
  // Drive one stimulus cycle. rst = 1 pulls rst_n low at this falling edge:
  // o_dr_rvalid must drop before the next rising edge (asynchronous reset, sec 8)
  // ---------------------------------------------------------------------------
  task automatic drive_cmd(input spm_cmd_t c, input int n);
    i_soft_clr       = c.clr;
    i_dw_valid       = c.dw_v;
    i_dw_buf         = c.dw_buf;
    i_dw_bank        = c.dw_bank;
    i_dw_addr        = c.dw_addr;
    i_dw_data        = c.dw_data;
    i_dr_valid       = c.dr_v;
    i_dr_bank        = c.dr_bank;
    i_dr_addr        = c.dr_addr;
    i_comp_bank_a    = c.cb_a;
    i_comp_bank_b    = c.cb_b;
    i_comp_bank_bias = c.cb_bias;
    i_comp_bank_c    = c.cb_c;
    i_comp_active    = c.act;
    i_a_rd_en        = c.a_en;
    i_a_rd_row       = c.a_row;
    i_a_rd_k         = c.a_k;
    i_b_rd_en        = c.b_en;
    i_b_rd_k         = c.b_k;
    i_b_rd_col       = c.b_col;
    i_bias_rd_en     = c.bias_en;
    i_bias_rd_col    = c.bias_col;
    i_c_wr_en        = c.c_en;
    i_c_wr_fmt       = c.c_fmt;
    i_c_wr_row       = c.c_row;
    i_c_wr_col       = c.c_col;
    i_c_wr_mask      = c.c_mask;
    i_c_wr_data      = c.c_data;
    stim_xc          = c.xc;
    if (c.rst && rst_n) begin
      bit rv_before;
      rv_before = (o_dr_rvalid === 1'b1);
      rst_n = 1'b0;
      #1;
      log_check(o_dr_rvalid === 1'b0, "reset: async", $sformatf("line=%0d rst_n=0 (mid-cycle)", n),
                $sformatf("o_dr_rvalid exp=0 act=%b (before=%0b)", o_dr_rvalid, rv_before));
    end else if (!c.rst && !rst_n) begin
      rst_n = 1'b1;
    end
  endtask

  // ---------------------------------------------------------------------------
  // Play stim.txt: cycle n inputs at the falling edge, exp.txt line n checked at
  // the rising edge that ends the cycle (scoreboard)
  // ---------------------------------------------------------------------------
  task automatic run_stim();
    log_info("stim", tc_id, $sformatf("%0d cycles", stim.size()));
    for (int n = 0; n < stim.size(); n++) begin
      drive_cmd(stim[n], n);
      sb_line = n;
      @(negedge clk);
    end
    sb_line = -1;
    drive_idle();
    rst_n = 1'b1;
  endtask
