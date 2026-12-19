// =============================================================================
// sva/vpu_sva_trackers.svh — Gương Pipeline 4 tầng & Functional Coverage
// Được `include bên trong module vpu_sva_checker
// =============================================================================

  int sva_errors = 0;

  // Bộ đếm functional coverage (tương thích cả Verilator 5.020 & Questa)
  int cov_mode [0:3];
  int cov_shift [0:31];
  int cov_mask [0:7];
  int cov_col [0:3];
  int cov_clamp_pos   = 0;
  int cov_clamp_neg   = 0;
  int cov_relu_zero   = 0;
  int cov_mid_range   = 0;
  int cov_b2b_in      = 0;
  int cov_b2b_out     = 0;
  int cov_sclr_idle   = 0;
  int cov_sclr_active = 0;
  int cov_sclr_on_wr  = 0;
  int cov_bias_rd     = 0;
  int cov_total_wr    = 0;

  initial begin
    for (int i = 0; i < 4; i++)  cov_mode[i]  = 0;
    for (int i = 0; i < 32; i++) cov_shift[i] = 0;
    for (int i = 0; i < 8; i++)  cov_mask[i]  = 0;
    for (int i = 0; i < 4; i++)  cov_col[i]   = 0;
  end

  // Task bọc lỗi để tránh lỗi nội bộ V3Localize của Verilator 5.020 trong nhánh else SVA
  task automatic sva_fail(input string rule, input string msg);
    sva_errors++;
    $display("[t = %8s] [SVA %-20s] %s | FAIL", $sformatf("%0t", $time), rule, msg);
  endtask

  // ---------------------------------------------------------------------------
  // Gương black-box 4 tầng (quan sát 100% từ các port ngoài của DUT)
  // ---------------------------------------------------------------------------
  logic [LAT-1:0] vld_sr;
  logic [4:0]     row_sr  [0:LAT-1];
  logic [4:0]     col_sr  [0:LAT-1];
  logic [P-1:0]   mask_sr [0:LAT-1];

  logic prev_in_vld;
  logic prev_out_vld;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vld_sr       <= '0;
      prev_in_vld  <= 1'b0;
      prev_out_vld <= 1'b0;
      for (int s = 0; s < LAT; s++) begin
        row_sr[s]  <= 5'd0;
        col_sr[s]  <= 5'd0;
        mask_sr[s] <= '0;
      end
    end else if (i_soft_clr) begin
      if (chk_en) begin
        if (o_c_wr_en)        cov_sclr_on_wr  <= cov_sclr_on_wr + 1;
        else if (|vld_sr)     cov_sclr_active <= cov_sclr_active + 1;
        else                  cov_sclr_idle   <= cov_sclr_idle + 1;
      end
      vld_sr       <= '0;
      prev_in_vld  <= 1'b0;
      prev_out_vld <= 1'b0;
    end else begin
      vld_sr      <= {vld_sr[LAT-2:0], i_row_valid};
      row_sr[0]   <= i_row_idx;
      col_sr[0]   <= i_row_col;
      mask_sr[0]  <= i_row_mask;
      for (int s = 1; s < LAT; s++) begin
        row_sr[s]  <= row_sr[s-1];
        col_sr[s]  <= col_sr[s-1];
        mask_sr[s] <= mask_sr[s-1];
      end

      prev_in_vld  <= i_row_valid;
      prev_out_vld <= o_c_wr_en;

      if (chk_en) begin
        if (o_bias_rd_en)
          cov_bias_rd <= cov_bias_rd + 1;
        if (i_row_valid && prev_in_vld)
          cov_b2b_in <= cov_b2b_in + 1;
        if (o_c_wr_en && prev_out_vld)
          cov_b2b_out <= cov_b2b_out + 1;

        if (o_c_wr_en) begin
          int m_idx;
          cov_total_wr <= cov_total_wr + 1;
          cov_mode[{i_post_en, i_relu_en}] <= cov_mode[{i_post_en, i_relu_en}] + 1;
          cov_col[o_c_wr_col[4:3]] <= cov_col[o_c_wr_col[4:3]] + 1;

          m_idx = $countones(o_c_wr_mask) - 1;
          if (m_idx >= 0 && m_idx < 8)
            cov_mask[m_idx] <= cov_mask[m_idx] + 1;

          if (o_c_wr_fmt) begin
            cov_shift[i_quant_shift] <= cov_shift[i_quant_shift] + 1;
            for (int c = 0; c < P; c++) begin
              if (o_c_wr_mask[c]) begin
                logic signed [7:0] yb;
                yb = $signed(o_c_wr_data[8*c +: 8]);
                if (yb == 8'sd127)
                  cov_clamp_pos <= cov_clamp_pos + 1;
                else if (yb == -8'sd128)
                  cov_clamp_neg <= cov_clamp_neg + 1;
                else if (i_relu_en && (yb == 8'sd0))
                  cov_relu_zero <= cov_relu_zero + 1;
                else
                  cov_mid_range <= cov_mid_range + 1;
              end
            end
          end
        end
      end
    end
  end

  task automatic print_cov_summary();
    int sh_hit, mask_hit, col_hit;
    sh_hit   = 0;
    mask_hit = 0;
    col_hit  = 0;
    for (int i = 0; i < 32; i++) if (cov_shift[i] > 0) sh_hit++;
    for (int i = 0; i < 8;  i++) if (cov_mask[i]  > 0) mask_hit++;
    for (int i = 0; i < 4;  i++) if (cov_col[i]   > 0) col_hit++;
    $display("[COV] wr=%0d bias_rd=%0d mode(00/01/10/11)=%0d/%0d/%0d/%0d sh=%0d/32 mask=%0d/8 col=%0d/4 clamp(+127/-128/relu0/mid)=%0d/%0d/%0d/%0d b2b(in/out)=%0d/%0d sclr(idle/act/wr)=%0d/%0d/%0d sva_err=%0d",
             cov_total_wr, cov_bias_rd,
             cov_mode[0], cov_mode[1], cov_mode[2], cov_mode[3],
             sh_hit, mask_hit, col_hit,
             cov_clamp_pos, cov_clamp_neg, cov_relu_zero, cov_mid_range,
             cov_b2b_in, cov_b2b_out,
             cov_sclr_idle, cov_sclr_active, cov_sclr_on_wr,
             sva_errors);
  endtask
