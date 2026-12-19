// =============================================================================
// sva/spm_sva_trackers.svh — conflict terms, previous-cycle state, coverage counters
// Included inside module spm_sva_checker
// =============================================================================

  int sva_errors = 0;

  // wrapper used in assertion else-branches (avoids a Verilator 5.020 internal error)
  task automatic sva_fail(input string rule, input string msg);
    sva_errors++;
    $display("[t = %10s] [SVA %-18s] %s | FAIL", $sformatf("%0t", $time), rule, msg);
  endtask

  // ---------------------------------------------------------------------------
  // 1. AS-02 terms from the ports (spec sec 5 "Chọn bên truy cập", AS-02)
  // ---------------------------------------------------------------------------
  logic       dw_a, dw_b, dw_bias;
  logic [7:0] c_touch;          // C sub-banks written by the row write
  logic       conflict_sub;     // one sub-bank selected by both sides
  logic       conflict_bank;    // bank-level rule

  assign dw_a    = i_dw_valid && (i_dw_buf == 2'd0);
  assign dw_b    = i_dw_valid && (i_dw_buf == 2'd1);
  assign dw_bias = i_dw_valid && (i_dw_buf == 2'd2);

  always_comb begin
    for (int s = 0; s < 8; s++) begin
      if (!i_c_wr_fmt) c_touch[s] = i_c_wr_en && i_c_wr_mask[s];
      else             c_touch[s] = i_c_wr_en && (2'(s / 2) == i_c_wr_col[4:3]) && (|i_c_wr_mask[4*(s % 2) +: 4]);
    end
  end

  assign conflict_sub  = (dw_a    && i_a_rd_en    && (i_dw_bank == i_comp_bank_a))    ||
                         (dw_b    && i_b_rd_en    && (i_dw_bank == i_comp_bank_b))    ||
                         (dw_bias && i_bias_rd_en && (i_dw_bank == i_comp_bank_bias)) ||
                         (i_dr_valid && (i_dr_bank == i_comp_bank_c) && c_touch[i_dr_addr[2:0]]);
  assign conflict_bank = (dw_a    && (i_dw_bank == i_comp_bank_a))                    ||
                         (dw_b    && (i_dw_bank == i_comp_bank_b))                    ||
                         (dw_bias && i_bias_rd_en && (i_dw_bank == i_comp_bank_bias)) ||
                         (i_dr_valid && (i_dr_bank == i_comp_bank_c));

  // ---------------------------------------------------------------------------
  // 2. Previous-cycle state (for AS-05 and the back-to-back coverage)
  // ---------------------------------------------------------------------------
  logic       rd_acc_d1;        // accepted DMA read in the previous cycle (no clear)
  logic       act_d1;
  logic [3:0] cb_d1;            // {a, b, bias, c} compute banks of the previous cycle
  logic       dw_a_d1, dw_b_d1, dw_bias_d1;
  logic       cwr_d1;
  logic       bank_d1;          // i_dw_bank of the previous cycle
  logic       cbank_d1;         // i_comp_bank_c of the previous cycle

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_acc_d1  <= 1'b0;
      act_d1     <= 1'b0;
      cb_d1      <= '0;
      dw_a_d1    <= 1'b0;
      dw_b_d1    <= 1'b0;
      dw_bias_d1 <= 1'b0;
      cwr_d1     <= 1'b0;
      bank_d1    <= 1'b0;
      cbank_d1   <= 1'b0;
    end else begin
      rd_acc_d1  <= i_dr_valid && !i_soft_clr;
      act_d1     <= i_comp_active;
      cb_d1      <= {i_comp_bank_a, i_comp_bank_b, i_comp_bank_bias, i_comp_bank_c};
      dw_a_d1    <= dw_a;
      dw_b_d1    <= dw_b;
      dw_bias_d1 <= dw_bias;
      cwr_d1     <= i_c_wr_en;
      bank_d1    <= i_dw_bank;
      cbank_d1   <= i_comp_bank_c;
    end
  end

  // ---------------------------------------------------------------------------
  // 3. Functional coverage counters (Verilator 5.020 and Questa)
  // ---------------------------------------------------------------------------
  int cov_dw[3][2];             // DMA writes per buffer (A, B, BIAS) and bank
  int cov_dr[2];                // DMA C reads per bank
  int cov_rd_a[2], cov_rd_b[2], cov_rd_bias[2];
  int cov_wr_c[2][2];           // C row writes per fmt and bank
  int cov_c_part     = 0;       // C row write with partial mask
  int cov_c_zero     = 0;       // C row write with mask 0
  int cov_all6       = 0;       // all six ports in one cycle
  int cov_bias_share = 0;       // DMA BIAS write into the compute BIAS bank, bias reads off
  int cov_xc         = 0;       // AS-02 conflict cycles (intended)
  int cov_xc_sub     = 0;       // ... with a shared sub-bank (DMA wins)
  int cov_raw_ab     = 0;       // compute read of A/B/BIAS right after a DMA write, same bank
  int cov_raw_c      = 0;       // DMA C read right after a C row write, same bank
  int cov_clr_rd     = 0;       // soft clear with a DMA read in the same cycle
  int cov_clr_rv     = 0;       // soft clear while o_dr_rvalid = 1
  int cov_rst        = 0;       // resets during the stimulus
  int cov_rst_rv     = 0;       // reset asserted while o_dr_rvalid = 1

  initial begin
    foreach (cov_dw[i, j])   cov_dw[i][j]   = 0;
    foreach (cov_wr_c[i, j]) cov_wr_c[i][j] = 0;
    for (int b = 0; b < 2; b++) begin
      cov_dr[b] = 0; cov_rd_a[b] = 0; cov_rd_b[b] = 0; cov_rd_bias[b] = 0;
    end
  end

  always @(posedge clk) begin
    if (rst_n && chk_en) begin
      if (dw_a)         cov_dw[0][i_dw_bank]++;
      if (dw_b)         cov_dw[1][i_dw_bank]++;
      if (dw_bias)      cov_dw[2][i_dw_bank]++;
      if (i_dr_valid)   cov_dr[i_dr_bank]++;
      if (i_a_rd_en)    cov_rd_a[i_comp_bank_a]++;
      if (i_b_rd_en)    cov_rd_b[i_comp_bank_b]++;
      if (i_bias_rd_en) cov_rd_bias[i_comp_bank_bias]++;
      if (i_c_wr_en) begin
        cov_wr_c[i_c_wr_fmt][i_comp_bank_c]++;
        if (i_c_wr_mask == '0)      cov_c_zero++;
        else if (i_c_wr_mask != '1) cov_c_part++;
      end
      if (i_dw_valid && i_dr_valid && i_a_rd_en && i_b_rd_en && i_bias_rd_en && i_c_wr_en) cov_all6++;
      if (dw_bias && i_comp_active && !i_bias_rd_en && (i_dw_bank == i_comp_bank_bias)) cov_bias_share++;
      if (i_comp_active && conflict_bank) begin
        cov_xc++;
        if (conflict_sub) cov_xc_sub++;
      end
      if ((dw_a_d1 && i_a_rd_en && bank_d1 == i_comp_bank_a) ||
          (dw_b_d1 && i_b_rd_en && bank_d1 == i_comp_bank_b) ||
          (dw_bias_d1 && i_bias_rd_en && bank_d1 == i_comp_bank_bias)) cov_raw_ab++;
      if (cwr_d1 && i_dr_valid && cbank_d1 == i_dr_bank) cov_raw_c++;
      if (i_soft_clr && i_dr_valid)  cov_clr_rd++;
      if (i_soft_clr && o_dr_rvalid) cov_clr_rv++;
    end
  end

  // rst_n falls between edges; the DUT clears rvalid with a nonblocking update,
  // so this block still sees the value just before the drop
  always @(negedge rst_n) begin
    if (chk_en) begin
      cov_rst++;
      if (o_dr_rvalid === 1'b1) cov_rst_rv++;
    end
  end

  task automatic print_cov_summary();
    $display("[COV] dw A=%0d/%0d B=%0d/%0d BIAS=%0d/%0d dr=%0d/%0d rd A=%0d/%0d B=%0d/%0d BIAS=%0d/%0d (bank 0/1)",
             cov_dw[0][0], cov_dw[0][1], cov_dw[1][0], cov_dw[1][1], cov_dw[2][0], cov_dw[2][1],
             cov_dr[0], cov_dr[1], cov_rd_a[0], cov_rd_a[1], cov_rd_b[0], cov_rd_b[1],
             cov_rd_bias[0], cov_rd_bias[1]);
    $display("[COV] wr C int32=%0d/%0d int8=%0d/%0d part=%0d zero=%0d all6=%0d bias_share=%0d xc=%0d xc_sub=%0d raw(ab/c)=%0d/%0d clr(rd/rv)=%0d/%0d rst=%0d rst_rv=%0d sva_err=%0d",
             cov_wr_c[0][0], cov_wr_c[0][1], cov_wr_c[1][0], cov_wr_c[1][1], cov_c_part, cov_c_zero,
             cov_all6, cov_bias_share, cov_xc, cov_xc_sub, cov_raw_ab, cov_raw_c,
             cov_clr_rd, cov_clr_rv, cov_rst, cov_rst_rv, sva_errors);
  endtask
