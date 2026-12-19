// =============================================================================
// gemm_dma_engine.sv — Khối DMA AXI4-Full master 2 kênh độc lập
// Spec : docs/modules/dma_engine/gemm_dma_engine_spec.pdf
// Module con: gemm_dma_agen (u_agen_rd, u_agen_wr), gemm_dma_rd (u_rd),
//             gemm_dma_wr (u_wr), gemm_dma_wfifo (u_wfifo)
// =============================================================================
module gemm_dma_engine #(
  parameter int MAX_BURST_BEATS = 16
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_soft_clr,
  // ---- Lệnh kênh đọc
  input  logic              i_rd_start,
  input  logic [1:0]        i_rd_dst,
  input  logic [31:0]       i_rd_base,
  input  logic [5:0]        i_rd_rows,
  input  logic [5:0]        i_rd_rwords,
  input  logic [15:0]       i_rd_stride,
  input  logic              i_rd_bank,
  input  logic              i_rd_abort,
  output logic              o_rd_busy,
  output logic              o_rd_done,
  output logic              o_rd_error,
  output logic              o_desc_valid,
  output logic [3:0]        o_desc_idx,
  output logic [31:0]       o_desc_data,
  // ---- Lệnh kênh ghi
  input  logic              i_wr_start,
  input  logic              i_wr_fmt,
  input  logic [31:0]       i_wr_base,
  input  logic [5:0]        i_wr_rows,
  input  logic [5:0]        i_wr_rwords,
  input  logic [15:0]       i_wr_stride,
  input  logic              i_wr_bank,
  input  logic              i_wr_abort,
  output logic              o_wr_busy,
  output logic              o_wr_done,
  output logic              o_wr_error,
  // ---- Cổng ghi scratchpad (A, B, BIAS)
  output logic              o_spm_wr_valid,
  output logic [1:0]        o_spm_wr_buf,
  output logic              o_spm_wr_bank,
  output logic [9:0]        o_spm_wr_addr,
  output logic [31:0]       o_spm_wr_data,
  input  logic              i_spm_wr_ready,
  // ---- Cổng đọc scratchpad (C)
  output logic              o_spm_rd_valid,
  output logic              o_spm_rd_bank,
  output logic [9:0]        o_spm_rd_addr,
  input  logic              i_spm_rd_ready,
  input  logic              i_spm_rd_rvalid,
  input  logic [31:0]       i_spm_rd_rdata,
  // ---- AXI4 master (25 port, bảng 6-3 spec hệ thống)
  output logic [31:0]       m_axi_araddr,
  output logic [7:0]        m_axi_arlen,
  output logic [2:0]        m_axi_arsize,
  output logic [1:0]        m_axi_arburst,
  output logic              m_axi_arvalid,
  input  logic              m_axi_arready,
  input  logic [31:0]       m_axi_rdata,
  input  logic [1:0]        m_axi_rresp,
  input  logic              m_axi_rlast,
  input  logic              m_axi_rvalid,
  output logic              m_axi_rready,
  output logic [31:0]       m_axi_awaddr,
  output logic [7:0]        m_axi_awlen,
  output logic [2:0]        m_axi_awsize,
  output logic [1:0]        m_axi_awburst,
  output logic              m_axi_awvalid,
  input  logic              m_axi_awready,
  output logic [31:0]       m_axi_wdata,
  output logic [3:0]        m_axi_wstrb,
  output logic              m_axi_wlast,
  output logic              m_axi_wvalid,
  input  logic              m_axi_wready,
  input  logic [1:0]        m_axi_bresp,
  input  logic              m_axi_bvalid,
  output logic              m_axi_bready
);

  localparam int WFIFO_DEPTH = 4;

  // ---- Kiểm tra tham số lúc elaboration ----
  if (MAX_BURST_BEATS < 1 || MAX_BURST_BEATS > 256) begin : g_bad_burst
    $error("MAX_BURST_BEATS phải trong 1 … 256");
  end

  // ---- Dây nối kênh đọc ----
  logic        rd_agen_load;
  logic        rd_agen_has_burst;
  logic [31:0] rd_agen_burst_addr;
  logic [8:0]  rd_agen_burst_beats;
  logic        rd_agen_burst_next;
  logic        rd_agen_word_next;
  logic [9:0]  rd_agen_spm_addr;
  logic [3:0]  rd_agen_word_idx;

  // ---- Dây nối kênh ghi ----
  logic        wr_agen_load;
  logic        wr_agen_has_burst;
  logic [31:0] wr_agen_burst_addr;
  logic [8:0]  wr_agen_burst_beats;
  logic        wr_agen_burst_next;
  logic        wr_agen_word_next;
  logic [9:0]  wr_agen_spm_addr;
  logic [3:0]  wr_agen_word_idx;
  logic        _unused_wr_word_idx;
  assign _unused_wr_word_idx = &{1'b0, wr_agen_word_idx, 1'b0};

  logic        wfifo_clr;
  logic        wfifo_push;
  logic [31:0] wfifo_din;
  logic        wfifo_pop;
  logic [31:0] wfifo_head;
  logic        wfifo_empty;
  logic [2:0]  wfifo_cnt;

  // ===========================================================================
  // Kênh đọc: u_agen_rd + u_rd
  // ===========================================================================
  gemm_dma_agen #(
    .MAX_BURST_BEATS(MAX_BURST_BEATS)
  ) u_agen_rd (
    .clk           (clk),
    .rst_n         (rst_n),
    .i_soft_clr    (i_soft_clr),
    .i_load        (rd_agen_load),
    .i_base        (i_rd_base),
    .i_rows        (i_rd_rows),
    .i_rwords      (i_rd_rwords),
    .i_stride      (i_rd_stride),
    .i_wide        (i_rd_dst == 2'd2),
    .o_has_burst   (rd_agen_has_burst),
    .o_burst_addr  (rd_agen_burst_addr),
    .o_burst_beats (rd_agen_burst_beats),
    .i_burst_next  (rd_agen_burst_next),
    .i_word_next   (rd_agen_word_next),
    .o_spm_addr    (rd_agen_spm_addr),
    .o_word_idx    (rd_agen_word_idx)
  );

  gemm_dma_rd u_rd (
    .clk                (clk),
    .rst_n              (rst_n),
    .i_soft_clr         (i_soft_clr),
    .i_rd_start         (i_rd_start),
    .i_rd_dst           (i_rd_dst),
    .i_rd_base          (i_rd_base),
    .i_rd_rows          (i_rd_rows),
    .i_rd_rwords        (i_rd_rwords),
    .i_rd_stride        (i_rd_stride),
    .i_rd_bank          (i_rd_bank),
    .i_rd_abort         (i_rd_abort),
    .o_rd_busy          (o_rd_busy),
    .o_rd_done          (o_rd_done),
    .o_rd_error         (o_rd_error),
    .o_desc_valid       (o_desc_valid),
    .o_desc_idx         (o_desc_idx),
    .o_desc_data        (o_desc_data),
    .o_agen_load        (rd_agen_load),
    .i_agen_has_burst   (rd_agen_has_burst),
    .i_agen_burst_addr  (rd_agen_burst_addr),
    .i_agen_burst_beats (rd_agen_burst_beats),
    .o_agen_burst_next  (rd_agen_burst_next),
    .o_agen_word_next   (rd_agen_word_next),
    .i_agen_spm_addr    (rd_agen_spm_addr),
    .i_agen_word_idx    (rd_agen_word_idx),
    .o_spm_wr_valid     (o_spm_wr_valid),
    .o_spm_wr_buf       (o_spm_wr_buf),
    .o_spm_wr_bank      (o_spm_wr_bank),
    .o_spm_wr_addr      (o_spm_wr_addr),
    .o_spm_wr_data      (o_spm_wr_data),
    .i_spm_wr_ready     (i_spm_wr_ready),
    .m_axi_araddr       (m_axi_araddr),
    .m_axi_arlen        (m_axi_arlen),
    .m_axi_arsize       (m_axi_arsize),
    .m_axi_arburst      (m_axi_arburst),
    .m_axi_arvalid      (m_axi_arvalid),
    .m_axi_arready      (m_axi_arready),
    .m_axi_rdata        (m_axi_rdata),
    .m_axi_rresp        (m_axi_rresp),
    .m_axi_rlast        (m_axi_rlast),
    .m_axi_rvalid       (m_axi_rvalid),
    .m_axi_rready       (m_axi_rready)
  );

  // ===========================================================================
  // Kênh ghi: u_agen_wr + u_wfifo + u_wr
  // ===========================================================================
  gemm_dma_agen #(
    .MAX_BURST_BEATS(MAX_BURST_BEATS)
  ) u_agen_wr (
    .clk           (clk),
    .rst_n         (rst_n),
    .i_soft_clr    (i_soft_clr),
    .i_load        (wr_agen_load),
    .i_base        (i_wr_base),
    .i_rows        (i_wr_rows),
    .i_rwords      (i_wr_rwords),
    .i_stride      (i_wr_stride),
    .i_wide        (i_wr_fmt == 1'b0),
    .o_has_burst   (wr_agen_has_burst),
    .o_burst_addr  (wr_agen_burst_addr),
    .o_burst_beats (wr_agen_burst_beats),
    .i_burst_next  (wr_agen_burst_next),
    .i_word_next   (wr_agen_word_next),
    .o_spm_addr    (wr_agen_spm_addr),
    .o_word_idx    (wr_agen_word_idx)
  );

  gemm_dma_wfifo #(
    .DEPTH(WFIFO_DEPTH)
  ) u_wfifo (
    .clk     (clk),
    .rst_n   (rst_n),
    .i_clr   (wfifo_clr),
    .i_push  (wfifo_push),
    .i_din   (wfifo_din),
    .i_pop   (wfifo_pop),
    .o_head  (wfifo_head),
    .o_empty (wfifo_empty),
    .o_cnt   (wfifo_cnt)
  );

  gemm_dma_wr #(
    .WFIFO_DEPTH(WFIFO_DEPTH)
  ) u_wr (
    .clk                (clk),
    .rst_n              (rst_n),
    .i_soft_clr         (i_soft_clr),
    .i_wr_start         (i_wr_start),
    .i_wr_base          (i_wr_base),
    .i_wr_rows          (i_wr_rows),
    .i_wr_rwords        (i_wr_rwords),
    .i_wr_stride        (i_wr_stride),
    .i_wr_bank          (i_wr_bank),
    .i_wr_abort         (i_wr_abort),
    .o_wr_busy          (o_wr_busy),
    .o_wr_done          (o_wr_done),
    .o_wr_error         (o_wr_error),
    .o_agen_load        (wr_agen_load),
    .i_agen_has_burst   (wr_agen_has_burst),
    .i_agen_burst_addr  (wr_agen_burst_addr),
    .i_agen_burst_beats (wr_agen_burst_beats),
    .o_agen_burst_next  (wr_agen_burst_next),
    .o_agen_word_next   (wr_agen_word_next),
    .i_agen_spm_addr    (wr_agen_spm_addr),
    .o_wfifo_clr        (wfifo_clr),
    .o_wfifo_push       (wfifo_push),
    .o_wfifo_din        (wfifo_din),
    .o_wfifo_pop        (wfifo_pop),
    .i_wfifo_head       (wfifo_head),
    .i_wfifo_empty      (wfifo_empty),
    .i_wfifo_cnt        (wfifo_cnt),
    .o_spm_rd_valid     (o_spm_rd_valid),
    .o_spm_rd_bank      (o_spm_rd_bank),
    .o_spm_rd_addr      (o_spm_rd_addr),
    .i_spm_rd_ready     (i_spm_rd_ready),
    .i_spm_rd_rvalid    (i_spm_rd_rvalid),
    .i_spm_rd_rdata     (i_spm_rd_rdata),
    .m_axi_awaddr       (m_axi_awaddr),
    .m_axi_awlen        (m_axi_awlen),
    .m_axi_awsize       (m_axi_awsize),
    .m_axi_awburst      (m_axi_awburst),
    .m_axi_awvalid      (m_axi_awvalid),
    .m_axi_awready      (m_axi_awready),
    .m_axi_wdata        (m_axi_wdata),
    .m_axi_wstrb        (m_axi_wstrb),
    .m_axi_wlast        (m_axi_wlast),
    .m_axi_wvalid       (m_axi_wvalid),
    .m_axi_wready       (m_axi_wready),
    .m_axi_bresp        (m_axi_bresp),
    .m_axi_bvalid       (m_axi_bvalid),
    .m_axi_bready       (m_axi_bready)
  );

endmodule
