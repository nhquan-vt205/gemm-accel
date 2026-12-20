// =============================================================================
// sva/sa_sva_trackers.svh — mirrors, history and functional coverage counters
// Included inside module sa_sva_checker
// =============================================================================

  int sva_errors = 0;

  // wrapper used in assertion else-branches (avoids a Verilator 5.020 internal error)
  task automatic sva_fail(input string rule, input string msg);
    sva_errors++;
    $display("[t = %10s] [SVA %-18s] %s | FAIL", $sformatf("%0t", $time), rule, msg);
  endtask

  // ---------------------------------------------------------------------------
  // 1. Mirrors from the spec (sec 5.6, par 3-2), built from ports only
  // ---------------------------------------------------------------------------
  logic           start_acc;          // i_pe_start accepted: idle and no clear
  logic           busy_m;             // o_busy mirror
  int             done_cnt;           // o_pe_done count since the last accepted start
  logic [L_VPU:0] final_hist;         // final_row of cycles t-1 .. t-(L_VPU+1)
  logic [L_VPU:0] clr_hist;           // reset or clear in those cycles
  logic           done_d1;            // o_pe_done in the previous cycle

  assign start_acc = i_pe_start && !busy_m && !i_soft_clr;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_m     <= 1'b0;
      done_cnt   <= 0;
      final_hist <= '0;
      clr_hist   <= '1;
      done_d1    <= 1'b0;
    end else begin
      if (i_soft_clr)      busy_m <= 1'b0;
      else if (start_acc)  busy_m <= 1'b1;
      else if (o_pe_done)  busy_m <= 1'b0;
      if (start_acc)       done_cnt <= 0;
      else if (o_pe_done)  done_cnt <= done_cnt + 1;
      final_hist <= {final_hist[L_VPU-1:0], final_row === 1'b1};
      clr_hist   <= {clr_hist[L_VPU-1:0], i_soft_clr === 1'b1};
      done_d1    <= (o_pe_done === 1'b1);
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Functional coverage counters (Verilator 5.020 and Questa)
  // ---------------------------------------------------------------------------
  int cov_start         = 0;   // accepted starts
  int cov_start_b2b     = 0;   // start in the cycle right after o_pe_done
  int cov_start_clr     = 0;   // start and clear in the same cycle
  int cov_spurious      = 0;   // start while busy (ignored)
  int cov_k_bubble      = 0;   // K < 8 (bubble slots)
  int cov_k_full        = 0;   // K >= 8
  int cov_m_part        = 0;   // M not multiple of 8
  int cov_n_part        = 0;   // N not multiple of 8
  int cov_row_full      = 0;   // row segment with mask 8'hFF
  int cov_row_part      = 0;   // row segment with partial mask
  int cov_done          = 0;
  int cov_sclr_idle     = 0;   // clear while idle
  int cov_sclr_issue    = 0;   // clear during reads
  int cov_sclr_drain    = 0;   // clear while busy, no read, before final
  int cov_sclr_doneline = 0;   // clear between final and o_pe_done
  int cov_sclr_done     = 0;   // clear in the o_pe_done cycle
  int cov_rst_busy      = 0;   // reset while busy

  always @(posedge clk) begin
    if (rst_n && chk_en) begin
      if (start_acc) begin
        cov_start++;
        if (done_d1)              cov_start_b2b++;
        if (dim_k < 8)            cov_k_bubble++;
        else                      cov_k_full++;
        if (dim_m[2:0] != 3'd0)   cov_m_part++;
        if (dim_n[2:0] != 3'd0)   cov_n_part++;
      end
      if (i_pe_start && i_soft_clr && !busy_m) cov_start_clr++;
      if (i_pe_start && busy_m)  cov_spurious++;
      if (o_row_valid === 1'b1) begin
        if (o_row_mask == '1)    cov_row_full++;
        else                     cov_row_part++;
      end
      if (o_pe_done === 1'b1)    cov_done++;
      if (i_soft_clr) begin
        if (!busy_m)                       cov_sclr_idle++;
        else if (o_pe_done)                cov_sclr_done++;
        else if (o_a_rd_en)                cov_sclr_issue++;
        else if (|final_hist)              cov_sclr_doneline++;
        else                               cov_sclr_drain++;
      end
    end
  end

  // busy_m is cleared by the same reset edge: sample the value of the last cycle
  logic busy_q = 1'b0;
  always @(posedge clk) busy_q <= busy_m;
  always @(negedge rst_n) begin
    if (busy_q === 1'b1) cov_rst_busy++;
  end

  task automatic print_cov_summary();
    $display("[COV] start=%0d b2b=%0d start+clr=%0d spurious=%0d K(<8/>=8)=%0d/%0d part(M/N)=%0d/%0d rows(full/part)=%0d/%0d done=%0d sclr(idle/issue/drain/doneline/done)=%0d/%0d/%0d/%0d/%0d rst_busy=%0d sva_err=%0d",
             cov_start, cov_start_b2b, cov_start_clr, cov_spurious, cov_k_bubble, cov_k_full,
             cov_m_part, cov_n_part, cov_row_full, cov_row_part, cov_done,
             cov_sclr_idle, cov_sclr_issue, cov_sclr_drain, cov_sclr_doneline, cov_sclr_done,
             cov_rst_busy, sva_errors);
  endtask
