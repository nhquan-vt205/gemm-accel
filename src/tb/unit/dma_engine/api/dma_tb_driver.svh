// =============================================================================
// api/dma_tb_driver.svh — Điều khiển Clock, Reset, Soft Clear & Phát lệnh DMA
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Điều khiển Clock, Reset bất đồng bộ và Soft Clear
  // ---------------------------------------------------------------------------
  task automatic step_cycles(input int n = 1);
    repeat (n) @(posedge clk);
  endtask

  task automatic drive_idle_inputs();
    i_soft_clr  = 1'b0;
    i_rd_start  = 1'b0;
    i_rd_dst    = 2'd0;
    i_rd_base   = 32'd0;
    i_rd_rows   = 6'd0;
    i_rd_rwords = 6'd0;
    i_rd_stride = 16'd0;
    i_rd_bank   = 1'b0;
    i_rd_abort  = 1'b0;
    i_wr_start  = 1'b0;
    i_wr_fmt    = 1'b0;
    i_wr_base   = 32'd0;
    i_wr_rows   = 6'd0;
    i_wr_rwords = 6'd0;
    i_wr_stride = 16'd0;
    i_wr_bank   = 1'b0;
    i_wr_abort  = 1'b0;
  endtask

  task automatic check_reset_outputs(input string tag);
    check_cond(o_rd_busy === 1'b0 && o_wr_busy === 1'b0, tag, "rst_n=0",
               $sformatf("busy exp=0,0 act=%b,%b", o_rd_busy, o_wr_busy));
    check_cond(o_rd_done === 1'b0 && o_rd_error === 1'b0 &&
               o_wr_done === 1'b0 && o_wr_error === 1'b0, tag, "rst_n=0",
               $sformatf("done/err exp=0000 act=%b%b%b%b", o_rd_done, o_rd_error, o_wr_done, o_wr_error));
    check_cond(m_axi_arvalid === 1'b0 && m_axi_awvalid === 1'b0 && m_axi_wvalid === 1'b0 &&
               o_spm_wr_valid === 1'b0 && o_spm_rd_valid === 1'b0 && o_desc_valid === 1'b0,
               tag, "rst_n=0",
               $sformatf("valids exp=000000 act=%b%b%b%b%b%b",
                         m_axi_arvalid, m_axi_awvalid, m_axi_wvalid,
                         o_spm_wr_valid, o_spm_rd_valid, o_desc_valid));
    check_cond(m_axi_bready === 1'b1 && m_axi_arsize === 3'b010 && m_axi_awsize === 3'b010 &&
               m_axi_arburst === 2'b01 && m_axi_awburst === 2'b01 && m_axi_wstrb === 4'b1111,
               tag, "rst_n=0",
               $sformatf("AS-11 bready=%b size=%b/%b burst=%b/%b strb=%b",
                         m_axi_bready, m_axi_arsize, m_axi_awsize,
                         m_axi_arburst, m_axi_awburst, m_axi_wstrb));
  endtask

  task automatic apply_reset(input int hold_cycles = 3, input bit check_async = 1'b0);
    proto_chk_en = 1'b0;
    @(negedge clk);
    #1;
    drive_idle_inputs();
    rst_n = 1'b0;
    #1;
    if (check_async) begin
      check_reset_outputs("async_reset");
    end
    repeat (hold_cycles) @(posedge clk);
    clear_rd_logs();
    clear_wr_logs();
    @(negedge clk);
    #1;
    rst_n = 1'b1;
    @(posedge clk);
    proto_chk_en = 1'b1;
  endtask

  task automatic pulse_soft_clr(input string tag = "soft_clr");
    @(negedge clk);
    #1;
    i_soft_clr = 1'b1;
    @(posedge clk);
    @(negedge clk);
    #1;
    i_soft_clr = 1'b0;
    #1;
    check_cond(!o_rd_busy && !o_wr_busy && !o_rd_done && !o_rd_error &&
               !o_wr_done && !o_wr_error && !m_axi_arvalid && !m_axi_awvalid &&
               !m_axi_wvalid && !o_spm_wr_valid && !o_spm_rd_valid && !o_desc_valid &&
               m_axi_bready === 1'b1,
               tag, "after i_soft_clr",
               $sformatf("rd_busy=%b wr_busy=%b ar=%b aw=%b w=%b bready=%b",
                         o_rd_busy, o_wr_busy, m_axi_arvalid, m_axi_awvalid, m_axi_wvalid, m_axi_bready));
    @(posedge clk);
  endtask

  // ---------------------------------------------------------------------------
  // 2. Phát lệnh DMA & Chờ hoàn tất (Command Issue & Wait API)
  // ---------------------------------------------------------------------------
  task automatic issue_rd_cmd(
    input logic [1:0]  dst,
    input logic [31:0] base,
    input logic [5:0]  rows,
    input logic [5:0]  rwords,
    input logic [15:0] stride,
    input logic        bank,
    output int         start_cyc
  );
    @(negedge clk);
    #1;
    i_rd_dst    = dst;
    i_rd_base   = base;
    i_rd_rows   = rows;
    i_rd_rwords = rwords;
    i_rd_stride = stride;
    i_rd_bank   = bank;
    i_rd_start  = 1'b1;
    @(posedge clk);
    start_cyc = cyc;
    @(negedge clk);
    #1;
    i_rd_start  = 1'b0;
    // Đảo toàn bộ tín hiệu lệnh ngay sau chu kỳ start để kiểm tra chốt tham số (Mục 3)
    i_rd_dst    = ~dst;
    i_rd_base   = base ^ 32'hFFFF_FFFC;
    i_rd_rows   = ~rows;
    i_rd_rwords = ~rwords;
    i_rd_stride = ~stride;
    i_rd_bank   = ~bank;
  endtask

  task automatic wait_rd_fin_pulse(
    output bit got_done,
    output bit got_err,
    output int fin_cyc,
    input  int max_cycles = 20000
  );
    int waited;
    got_done = 1'b0;
    got_err  = 1'b0;
    fin_cyc  = -1;
    waited   = 0;
    while (waited < max_cycles) begin
      @(posedge clk);
      waited++;
      if (o_rd_done || o_rd_error) begin
        got_done = o_rd_done;
        got_err  = o_rd_error;
        fin_cyc  = cyc;
        return;
      end
    end
    proto_fail("RD-TIMEOUT", $sformatf("wait_rd_fin_pulse exceeded %0d cycles", max_cycles));
  endtask

  task automatic wait_rd_finish(
    output bit got_done,
    output bit got_err,
    output int fin_cyc,
    input  int max_cycles = 20000
  );
    wait_rd_fin_pulse(got_done, got_err, fin_cyc, max_cycles);
    if (got_done || got_err) @(posedge clk); // chờ kênh quay về IDLE
  endtask

  task automatic issue_wr_cmd(
    input logic        fmt,
    input logic [31:0] base,
    input logic [5:0]  rows,
    input logic [5:0]  rwords,
    input logic [15:0] stride,
    input logic        bank,
    output int         start_cyc
  );
    @(negedge clk);
    #1;
    i_wr_fmt    = fmt;
    i_wr_base   = base;
    i_wr_rows   = rows;
    i_wr_rwords = rwords;
    i_wr_stride = stride;
    i_wr_bank   = bank;
    i_wr_start  = 1'b1;
    @(posedge clk);
    start_cyc = cyc;
    @(negedge clk);
    #1;
    i_wr_start  = 1'b0;
    // Đảo toàn bộ tín hiệu lệnh ngay sau chu kỳ start để kiểm tra chốt tham số (Mục 3)
    i_wr_fmt    = ~fmt;
    i_wr_base   = base ^ 32'hFFFF_FFFC;
    i_wr_rows   = ~rows;
    i_wr_rwords = ~rwords;
    i_wr_stride = ~stride;
    i_wr_bank   = ~bank;
  endtask

  task automatic wait_wr_fin_pulse(
    output bit got_done,
    output bit got_err,
    output int fin_cyc,
    input  int max_cycles = 30000
  );
    int waited;
    got_done = 1'b0;
    got_err  = 1'b0;
    fin_cyc  = -1;
    waited   = 0;
    while (waited < max_cycles) begin
      @(posedge clk);
      waited++;
      if (o_wr_done || o_wr_error) begin
        got_done = o_wr_done;
        got_err  = o_wr_error;
        fin_cyc  = cyc;
        return;
      end
    end
    proto_fail("WR-TIMEOUT", $sformatf("wait_wr_fin_pulse exceeded %0d cycles", max_cycles));
  endtask

  task automatic wait_wr_finish(
    output bit got_done,
    output bit got_err,
    output int fin_cyc,
    input  int max_cycles = 30000
  );
    wait_wr_fin_pulse(got_done, got_err, fin_cyc, max_cycles);
    if (got_done || got_err) @(posedge clk); // chờ kênh quay về IDLE
  endtask
