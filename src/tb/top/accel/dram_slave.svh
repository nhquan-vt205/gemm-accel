// =============================================================================
// dram_slave.svh — DRAM mô phỏng sau cổng AXI4 master của accelerator.
//
// Bộ nhớ thưa theo byte: chỉ byte nào testcase nạp hoặc DUT ghi mới tồn tại,
// nên mọi lần ghi ra ngoài vùng kết quả đều lộ ra ở phép so ảnh DRAM cuối bài.
// Slave nhận một burst mỗi chiều, chèn chờ ở AR, R, AW và W theo simulation seed,
// và trả SLVERR cho burst nào chạm địa chỉ lỗi do testcase chỉ định.
// Mọi burst phải là INCR, 4 byte một beat, không quá MAX_BURST_BEATS beat,
// nằm gọn trong một trang 4 KiB (AXI-02, AXI-03).
// =============================================================================

logic [7:0] mem     [int];   // ảnh DRAM hiện tại
logic [7:0] ref_mem [int];   // ảnh DRAM mong đợi sau tác vụ cuối
bit         wrote   [int];   // byte DUT đã ghi, để bắt ghi lạc vùng

int rd_err_addr = -1;        // -1: không chèn lỗi
int wr_err_addr = -1;

function automatic logic [31:0] mem_rd32(input logic [31:0] a);
  logic [31:0] v;
  v = 0;
  for (int e = 0; e < 4; e++)
    if (mem.exists(int'(a) + e)) v[8*e +: 8] = mem[int'(a) + e];
  return v;
endfunction

function automatic bit covers(input logic [31:0] base, input logic [7:0] len,
                              input int err);
  return err >= 0 && int'(base) <= err && err < int'(base) + 4 * (int'(len) + 1);
endfunction

function automatic bit legal_burst(input logic [31:0] base, input logic [7:0] len,
                                   input logic [2:0] size, input logic [1:0] burst);
  return base[1:0] == 2'b00 && size == 3'd2 && burst == 2'b01 &&
         int'(len) + 1 <= MAX_BURST_BEATS &&
         int'(base[11:0]) + (int'(len) + 1) * 4 <= 4096;
endfunction

// ---- trạng thái kênh ---------------------------------------------------------
int          r_beats, w_beats;
logic [31:0] r_addr, w_addr;
logic        r_bad, w_bad;
logic [31:0] stall_rng;

// Mức chờ: 0 không bao giờ chờ, 3 chờ nhiều nhất.
wire stall_ar = STALL_LVL != 0 && stall_rng[1:0]  < STALL_LVL[1:0];
wire stall_r  = STALL_LVL != 0 && stall_rng[9:8]  < STALL_LVL[1:0];
wire stall_aw = STALL_LVL != 0 && stall_rng[17:16] < STALL_LVL[1:0];
wire stall_w  = STALL_LVL != 0 && stall_rng[25:24] < STALL_LVL[1:0];

assign m_axi_arready = (r_beats == 0) && !stall_ar;
assign m_axi_rvalid  = (r_beats > 0) && !stall_r;
assign m_axi_rlast   = r_beats == 1;
assign m_axi_rdata   = mem_rd32(r_addr);
assign m_axi_rresp   = r_bad ? 2'b10 : 2'b00;

assign m_axi_awready = (w_beats == 0) && !m_axi_bvalid && !stall_aw;
assign m_axi_wready  = (w_beats > 0) && !stall_w;
assign m_axi_bresp   = w_bad ? 2'b10 : 2'b00;

// ---- số liệu lưu lượng --------------------------------------------------------
int rd_bursts, wr_bursts, rd_beats_tot, wr_beats_tot, axi_stall_cycles;

always @(posedge clk) begin
  if (!rst_n) begin
    stall_rng <= seed == 0 ? 32'd1 : seed;
    r_beats <= 0;
    w_beats <= 0;
    r_bad <= 0;
    w_bad <= 0;
    m_axi_bvalid <= 0;
  end else begin
    stall_rng <= {stall_rng[30:0],
                  stall_rng[31] ^ stall_rng[21] ^ stall_rng[1] ^ stall_rng[0]};
    if ((m_axi_arvalid && !m_axi_arready) || (m_axi_wvalid && !m_axi_wready) ||
        (m_axi_awvalid && !m_axi_awready))
      axi_stall_cycles <= axi_stall_cycles + 1;

    // ---------------- kênh đọc
    if (m_axi_arvalid && m_axi_arready) begin
      if (!legal_burst(m_axi_araddr, m_axi_arlen, m_axi_arsize, m_axi_arburst))
        $fatal(1, "TEST FAILED: illegal AR burst addr=%h len=%0d size=%0d burst=%0d",
               m_axi_araddr, m_axi_arlen, m_axi_arsize, m_axi_arburst);
      r_beats <= int'(m_axi_arlen) + 1;
      r_addr  <= m_axi_araddr;
      r_bad   <= covers(m_axi_araddr, m_axi_arlen, rd_err_addr);
      rd_bursts <= rd_bursts + 1;
    end else if (m_axi_rvalid && m_axi_rready) begin
      r_beats <= r_beats - 1;
      r_addr  <= r_addr + 4;
      rd_beats_tot <= rd_beats_tot + 1;
    end

    // ---------------- kênh ghi
    if (m_axi_awvalid && m_axi_awready) begin
      if (!legal_burst(m_axi_awaddr, m_axi_awlen, m_axi_awsize, m_axi_awburst))
        $fatal(1, "TEST FAILED: illegal AW burst addr=%h len=%0d size=%0d burst=%0d",
               m_axi_awaddr, m_axi_awlen, m_axi_awsize, m_axi_awburst);
      w_beats <= int'(m_axi_awlen) + 1;
      w_addr  <= m_axi_awaddr;
      w_bad   <= covers(m_axi_awaddr, m_axi_awlen, wr_err_addr);
      wr_bursts <= wr_bursts + 1;
    end
    if (m_axi_wvalid && m_axi_wready) begin
      if (w_beats == 0) $fatal(1, "TEST FAILED: W beat without AW");
      if (m_axi_wlast != (w_beats == 1)) $fatal(1, "TEST FAILED: WLAST at beat %0d", w_beats);
      for (int e = 0; e < 4; e++)
        if (m_axi_wstrb[e]) begin
          mem[int'(w_addr) + e]   = m_axi_wdata[8*e +: 8];
          wrote[int'(w_addr) + e] = 1;
        end
      w_addr <= w_addr + 4;
      w_beats <= w_beats - 1;
      wr_beats_tot <= wr_beats_tot + 1;
      if (m_axi_wlast) m_axi_bvalid <= 1;
    end
    if (m_axi_bvalid && m_axi_bready) m_axi_bvalid <= 0;
  end
end
