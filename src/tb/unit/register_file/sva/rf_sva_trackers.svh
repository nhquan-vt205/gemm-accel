// =============================================================================
// sva/rf_sva_trackers.svh — Trạng thái tái tạo từ port & Functional Coverage
// Được `include bên trong module rf_sva_checker
// =============================================================================

  int sva_errors = 0;

  // Task bọc lỗi để tránh lỗi nội bộ V3Localize của Verilator 5.020 trong nhánh else SVA
  task automatic sva_fail(input string rule, input string msg);
    sva_errors++;
    $display("[t = %8s] [SVA %-20s] %s | FAIL", $sformatf("%0t", $time), rule, msg);
  endtask

  // ---------------------------------------------------------------------------
  // 1. busy_flag tái tạo từ port
  //    Chấp nhận START: busy_flag lên 1 cùng cạnh với o_start_pulse, nên chu kỳ có o_start_pulse là chu kỳ
  //    busy đầu tiên. Ưu tiên: i_soft_clr > chấp nhận START > done/err (spec).
  // ---------------------------------------------------------------------------
  logic trk_busy;
  logic busy_view;
  assign busy_view = trk_busy | o_start_pulse;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n)          trk_busy <= 1'b0;
    else if (i_soft_clr) trk_busy <= 1'b0;
    else                 trk_busy <= busy_view & ~(i_done_pulse | i_err_pulse);
  end

  // ---------------------------------------------------------------------------
  // 2. Word đang được đọc: chốt addr[11:2] ở bắt tay AR, giữ suốt lúc rvalid = 1
  //    (slave chỉ nhận AR mới sau khi R đã bắt tay)
  // ---------------------------------------------------------------------------
  logic [9:0] rd_word;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n)                              rd_word <= 10'd0;
    else if (s_axi_arvalid && s_axi_arready) rd_word <= s_axi_araddr[11:2];
  end

  // Word index (offset / 4) theo bảng thanh ghi của spec
  localparam logic [9:0] W_STATUS = 10'h001;

  // Word có thể đọc ra khác 0: STATUS 0x04, HW_CONFIG 0x28, PERF 0x2C..0x38, DESC_PTR 0x40,
  // ERR_DESC_ADDR 0x44, DESC_DONE_CNT 0x48. Mọi word khác (CTRL, dự trữ, ngoài bản đồ) đọc 0.
  function automatic bit reads_nonzero(input logic [9:0] w);
    return (w == 10'h001) || (w == 10'h00A) || (w >= 10'h00B && w <= 10'h00E) ||
           (w == 10'h010) || (w == 10'h011) || (w == 10'h012);
  endfunction

  // ---------------------------------------------------------------------------
  // 3. Bộ đếm functional coverage (tương thích Verilator 5.020 & Questa)
  // ---------------------------------------------------------------------------
  // Một lệnh ghi đang xử lý. Chỉ phân loại khi nhận đủ cả AW và W.
  // Reset hủy nửa lệnh đang chờ nhưng giữ số liệu tích lũy của cả testcase.
  logic aw_pending, w_pending;
  wire aw_hs = s_axi_awvalid && s_axi_awready;
  wire w_hs  = s_axi_wvalid && s_axi_wready;
  wire aw_first = aw_pending && w_hs;
  wire w_first  = w_pending && aw_hs;

  always @(posedge clk or negedge rst_n) begin
    if (!rst_n || !chk_en) begin
      aw_pending <= 1'b0;
      w_pending  <= 1'b0;
    end else if (aw_hs || w_hs) begin
      aw_pending <= aw_hs && !w_hs && !w_pending;
      w_pending  <= w_hs && !aw_hs && !aw_pending;
    end
  end

  int cov_wr          = 0;   // B đã bắt tay
  int cov_rd          = 0;   // R đã bắt tay
  int cov_aw_first    = 0;   // AW bắt tay khi chưa có W
  int cov_w_first     = 0;   // W bắt tay khi chưa có AW
  int cov_aw_w_same   = 0;   // AW và W bắt tay cùng cạnh
  int cov_b_stall     = 0;   // chu kỳ bvalid && !bready
  int cov_r_stall     = 0;   // chu kỳ rvalid && !rready
  int cov_start       = 0;
  int cov_soft_req    = 0;
  int cov_done        = 0;
  int cov_err         = 0;
  int cov_sclr_idle   = 0;
  int cov_sclr_busy   = 0;
  int cov_status_busy = 0;   // đọc STATUS thấy BUSY
  int cov_status_done = 0;
  int cov_status_err  = 0;
  int cov_rd_zero     = 0;   // đọc CTRL / dự trữ / ngoài bản đồ

  always @(posedge clk) begin
    if (rst_n && chk_en) begin
      if (s_axi_bvalid && s_axi_bready) cov_wr <= cov_wr + 1;
      if (s_axi_rvalid && s_axi_rready) begin
        cov_rd <= cov_rd + 1;
        if (!reads_nonzero(rd_word)) cov_rd_zero <= cov_rd_zero + 1;
        if (rd_word == W_STATUS) begin
          if (s_axi_rdata[1]) cov_status_busy <= cov_status_busy + 1;
          if (s_axi_rdata[0]) cov_status_done <= cov_status_done + 1;
          if (s_axi_rdata[2]) cov_status_err  <= cov_status_err  + 1;
        end
      end
      if (aw_first)           cov_aw_first  <= cov_aw_first + 1;
      else if (w_first)       cov_w_first   <= cov_w_first + 1;
      else if (aw_hs && w_hs) cov_aw_w_same <= cov_aw_w_same + 1;
      if (s_axi_bvalid && !s_axi_bready) cov_b_stall  <= cov_b_stall  + 1;
      if (s_axi_rvalid && !s_axi_rready) cov_r_stall  <= cov_r_stall  + 1;
      if (o_start_pulse)                 cov_start    <= cov_start    + 1;
      if (o_soft_req)                    cov_soft_req <= cov_soft_req + 1;
      if (i_done_pulse)                  cov_done     <= cov_done     + 1;
      if (i_err_pulse)                   cov_err      <= cov_err      + 1;
      if (i_soft_clr) begin
        if (busy_view) cov_sclr_busy <= cov_sclr_busy + 1;
        else           cov_sclr_idle <= cov_sclr_idle + 1;
      end
    end
  end

  task automatic print_cov_summary();
    $display("[COV] wr=%0d rd=%0d aw/w order(aw first/w first/same)=%0d/%0d/%0d stall(b/r)=%0d/%0d start=%0d soft_req=%0d done=%0d err=%0d sclr(idle/busy)=%0d/%0d status(busy/done/err)=%0d/%0d/%0d rd_zero=%0d sva_err=%0d",
             cov_wr, cov_rd, cov_aw_first, cov_w_first, cov_aw_w_same, cov_b_stall, cov_r_stall,
             cov_start, cov_soft_req, cov_done, cov_err, cov_sclr_idle, cov_sclr_busy,
             cov_status_busy, cov_status_done, cov_status_err, cov_rd_zero, sva_errors);
  endtask
