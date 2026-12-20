// Kiểm tra đường lệnh với DMA RTL. Slave nhận một burst mỗi chiều,
// chèn chờ ở AR và W, chỉ trả B sau khi nhận WLAST.
logic spm_wr_valid;
logic [1:0] spm_wr_buf;
logic spm_wr_bank;
logic [9:0] spm_wr_addr;
logic [31:0] spm_wr_data;
logic spm_wr_ready;
logic spm_rd_valid;
logic spm_rd_bank;
logic [9:0] spm_rd_addr;
logic spm_rd_ready;
logic spm_rd_rvalid;
logic [31:0] spm_rd_rdata;
logic [31:0] m_axi_araddr;
logic [7:0] m_axi_arlen;
logic [2:0] m_axi_arsize;
logic [1:0] m_axi_arburst;
logic m_axi_arvalid;
logic m_axi_arready;
logic [31:0] m_axi_rdata;
logic [1:0] m_axi_rresp;
logic m_axi_rlast;
logic m_axi_rvalid;
logic m_axi_rready;
logic [31:0] m_axi_awaddr;
logic [7:0] m_axi_awlen;
logic [2:0] m_axi_awsize;
logic [1:0] m_axi_awburst;
logic m_axi_awvalid;
logic m_axi_awready;
logic [31:0] m_axi_wdata;
logic [3:0] m_axi_wstrb;
logic m_axi_wlast;
logic m_axi_wvalid;
logic m_axi_wready;
logic [1:0] m_axi_bresp;
logic m_axi_bvalid;
logic m_axi_bready;

  gemm_dma_engine u_dma (
    .clk, .rst_n, .i_soft_clr(soft_clr),
    .i_rd_start(rd_start), .i_rd_dst(rd_dst), .i_rd_base(rd_base), .i_rd_rows(rd_rows),
    .i_rd_rwords(rd_rwords), .i_rd_stride(rd_stride), .i_rd_bank(rd_bank), .i_rd_abort(rd_abort),
    .o_rd_busy(rd_busy), .o_rd_done(rd_done), .o_rd_error(rd_error),
    .o_desc_valid(desc_valid), .o_desc_idx(desc_idx), .o_desc_data(desc_data),
    .i_wr_start(wr_start), .i_wr_fmt(wr_fmt), .i_wr_base(wr_base), .i_wr_rows(wr_rows),
    .i_wr_rwords(wr_rwords), .i_wr_stride(wr_stride), .i_wr_bank(wr_bank), .i_wr_abort(wr_abort),
    .o_wr_busy(wr_busy), .o_wr_done(wr_done), .o_wr_error(wr_error),
    .o_spm_wr_valid(spm_wr_valid), .o_spm_wr_buf(spm_wr_buf), .o_spm_wr_bank(spm_wr_bank),
    .o_spm_wr_addr(spm_wr_addr), .o_spm_wr_data(spm_wr_data), .i_spm_wr_ready(spm_wr_ready),
    .o_spm_rd_valid(spm_rd_valid), .o_spm_rd_bank(spm_rd_bank), .o_spm_rd_addr(spm_rd_addr),
    .i_spm_rd_ready(spm_rd_ready), .i_spm_rd_rvalid(spm_rd_rvalid), .i_spm_rd_rdata(spm_rd_rdata),
    .m_axi_araddr, .m_axi_arlen, .m_axi_arsize, .m_axi_arburst, .m_axi_arvalid, .m_axi_arready,
    .m_axi_rdata, .m_axi_rresp, .m_axi_rlast, .m_axi_rvalid, .m_axi_rready,
    .m_axi_awaddr, .m_axi_awlen, .m_axi_awsize, .m_axi_awburst, .m_axi_awvalid, .m_axi_awready,
    .m_axi_wdata, .m_axi_wstrb, .m_axi_wlast, .m_axi_wvalid, .m_axi_wready,
    .m_axi_bresp, .m_axi_bvalid, .m_axi_bready
  );

logic [31:0] read_address, write_address;
int r_beats, w_beats, r_words, w_words;

// Đếm theo word đã truyền, độc lập với cách DMA gộp hàng và cắt burst.
function automatic logic [31:0] word_addr(input logic [31:0] base,
    input logic [15:0] step, input logic [5:0] width_words, input int idx);
  return base + (idx / int'(width_words)) * int'(step) + (idx % int'(width_words)) * 4;
endfunction

function automatic logic valid_burst(input logic [31:0] base, input logic [7:0] len,
    input logic [2:0] size, input logic [1:0] burst);
  return base[1:0] == 0 && size == 2 && burst == 1 && len < 16 &&
         int'(base[11:0]) + (int'(len) + 1) * 4 <= 4096;
endfunction
assign m_axi_arready = r_beats == 0 && delay_rng[1:0] != 0;
assign m_axi_rvalid = r_beats > 0;
assign m_axi_rlast = r_beats == 1;
assign m_axi_rdata = fetching && m_axi_rvalid ? d[fetch_idx][read_address[5:2]] : read_address;
assign m_axi_rresp = rd_bad ? 2'b10 : 2'b00;
assign m_axi_awready = w_beats == 0 && !m_axi_bvalid;
assign m_axi_wready = w_beats > 0 && delay_rng[5:4] != 0;
assign m_axi_bresp = wr_bad ? 2'b10 : 2'b00;
assign spm_wr_ready = 1;
assign spm_rd_ready = 1;

always @(posedge clk) begin
  // Slave AXI không nhận reset mềm của accelerator.
  if (!rst_n) begin
    r_beats <= 0;
    w_beats <= 0;
    r_words <= 0;
    w_words <= 0;
    m_axi_bvalid <= 0;
    spm_rd_rvalid <= 0;
  end else begin
    if (soft_clr && (r_beats != 0 || w_beats != 0 || m_axi_bvalid ||
                     m_axi_arvalid || m_axi_awvalid || m_axi_wvalid))
      $fatal(1,"TEST FAILED: outstanding AXI transaction at soft clear");
    if (rd_start) r_words <= 0;
    if (wr_start) w_words <= 0;
    if (rd_done && !rd_abort && r_words != int'(rd_rows) * int'(rd_rwords))
      $fatal(1,"TEST FAILED: read word count");
    if (wr_done && !wr_abort && w_words != int'(wr_rows) * int'(wr_rwords))
      $fatal(1,"TEST FAILED: write word count");
    spm_rd_rvalid <= spm_rd_valid;
    spm_rd_rdata <= {21'd0, spm_rd_bank, spm_rd_addr};
    if (m_axi_arvalid && m_axi_arready) begin
      if (!rd_busy || !valid_burst(m_axi_araddr, m_axi_arlen, m_axi_arsize, m_axi_arburst))
        $fatal(1,"TEST FAILED: invalid AR burst at %h",m_axi_araddr);
      r_beats <= int'(m_axi_arlen) + 1;
      read_address <= m_axi_araddr;
      if (fetching && m_axi_araddr != addr[fetch_idx])
        $fatal(1,"TEST FAILED: unexpected descriptor address");
    end else if (m_axi_rvalid && m_axi_rready) begin
      if (r_words >= int'(rd_rows) * int'(rd_rwords) ||
          read_address !== word_addr(rd_base, rd_stride, rd_rwords, r_words))
        $fatal(1,"TEST FAILED: read address %h at word %0d",read_address,r_words);
      r_words <= r_words + 1;
      r_beats <= r_beats - 1;
      read_address <= read_address + 4;
    end
    if (m_axi_awvalid && m_axi_awready) begin
      if (!wr_busy || !valid_burst(m_axi_awaddr, m_axi_awlen, m_axi_awsize, m_axi_awburst))
        $fatal(1,"TEST FAILED: invalid AW burst at %h",m_axi_awaddr);
      w_beats <= int'(m_axi_awlen) + 1;
      write_address <= m_axi_awaddr;
    end
    if (m_axi_wvalid && m_axi_wready) begin
      if (w_words >= int'(wr_rows) * int'(wr_rwords) ||
          write_address !== word_addr(wr_base, wr_stride, wr_rwords, w_words))
        $fatal(1,"TEST FAILED: write address %h at word %0d",write_address,w_words);
      if (m_axi_wstrb !== 4'hf) $fatal(1,"TEST FAILED: WSTRB");
      write_address <= write_address + 4;
      w_words <= w_words + 1;
      if (m_axi_wlast != (w_beats == 1)) $fatal(1,"TEST FAILED: WLAST");
      w_beats <= w_beats - 1;
      if (m_axi_wlast) m_axi_bvalid <= 1;
    end
    if (m_axi_bvalid && m_axi_bready) m_axi_bvalid <= 0;
    if (spm_wr_valid && (spm_wr_buf != rd_dst || spm_wr_bank != rd_bank))
      $fatal(1,"TEST FAILED: DMA load bank");
    if (spm_rd_valid && spm_rd_bank != wr_bank)
      $fatal(1,"TEST FAILED: DMA store bank");
  end
end
