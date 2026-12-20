// =============================================================================
// bfm/rf_tb_axil_bfm.svh — AXI4-Lite Master BFM (5 kênh AW, W, B, AR, R)
// Được `include bên trong module tb_gemm_register_file
//
// Mỗi kênh có một hàng đợi lệnh, thực hiện theo thứ tự. API (api/rf_tb_driver.svh) chỉ đẩy lệnh vào hàng đợi
// rồi chờ bộ đếm "đã xong"; không dùng fork/join, nên số kênh chạy song song không phụ thuộc lịch tiến trình
// của simulator.
//   - Cạnh xuống: lái valid/ready/payload cho chu kỳ kế (input của DUT ổn định trước cạnh lên).
//   - Cạnh lên  : ghi nhận bắt tay (valid && ready trước cạnh), lấy lệnh khỏi hàng đợi, chốt bresp/rdata.
// Ngữ nghĩa lệnh (tính từ lúc lệnh lên đầu hàng đợi):
//   - AW/W/AR {dly}  : để trống dly chu kỳ rồi giữ valid đến khi bắt tay.
//   - B/R {stall,pre}: pre = 1 thì ready = 1 trước khi có valid; pre = 0 thì chờ valid, giữ ready = 0 thêm
//                      stall chu kỳ rồi mới lên 1.
// Không có lệnh: valid = ready = 0; payload là giá trị rác cố định (0xDEAD_BEEF, wstrb = 4'hA).
// =============================================================================

  typedef struct {
    logic [31:0] addr;
    int          dly;
  } axil_addr_req_t;

  typedef struct {
    logic [31:0] data;
    logic [3:0]  strb;
    int          dly;
  } axil_w_req_t;

  typedef struct {
    int stall;
    bit pre;
  } axil_rsp_req_t;

  axil_addr_req_t aw_q[$];
  axil_w_req_t    w_q[$];
  axil_rsp_req_t  b_q[$];
  axil_addr_req_t ar_q[$];
  axil_rsp_req_t  r_q[$];

  // Số lệnh đã đẩy vào / đã bắt tay xong của từng kênh (chỉ tăng)
  int aw_issued = 0, aw_done = 0;
  int w_issued  = 0, w_done  = 0;
  int b_issued  = 0, b_done  = 0;
  int ar_issued = 0, ar_done = 0;
  int r_issued  = 0, r_done  = 0;

  // Kết quả của lần bắt tay gần nhất trên từng kênh (cyc tại cạnh bắt tay)
  int          aw_hs_cyc  = 0;
  int          w_hs_cyc   = 0;
  int          b_hs_cyc   = 0;
  int          ar_hs_cyc  = 0;
  int          r_hs_cyc   = 0;
  logic [1:0]  last_bresp = 2'b00;
  logic [31:0] last_rdata = 32'd0;
  logic [1:0]  last_rresp = 2'b00;

  // Trạng thái lệnh ở đầu hàng đợi: armed = đã nạp bộ đếm dly/stall
  bit aw_armed = 1'b0, w_armed = 1'b0, b_armed = 1'b0, ar_armed = 1'b0, r_armed = 1'b0;
  int aw_cnt   = 0,    w_cnt   = 0,    b_cnt   = 0,    ar_cnt   = 0,    r_cnt   = 0;

  // ---------------------------------------------------------------------------
  // 1. Cạnh xuống: lái kênh cho chu kỳ kế
  // ---------------------------------------------------------------------------
  always @(negedge clk) begin : axil_drive
    if (!rst_n) begin
      s_axi_awvalid = 1'b0; s_axi_awaddr = 32'hDEAD_BEEF;
      s_axi_wvalid  = 1'b0; s_axi_wdata  = 32'hDEAD_BEEF; s_axi_wstrb = 4'hA;
      s_axi_bready  = 1'b0;
      s_axi_arvalid = 1'b0; s_axi_araddr = 32'hDEAD_BEEF;
      s_axi_rready  = 1'b0;
    end else begin
      // ---- AW
      if (aw_q.size() == 0) begin
        s_axi_awvalid = 1'b0; s_axi_awaddr = 32'hDEAD_BEEF;
      end else begin
        if (!aw_armed) begin aw_armed = 1'b1; aw_cnt = aw_q[0].dly; end
        if (aw_cnt > 0) begin
          aw_cnt--;
          s_axi_awvalid = 1'b0; s_axi_awaddr = 32'hDEAD_BEEF;
        end else begin
          s_axi_awvalid = 1'b1; s_axi_awaddr = aw_q[0].addr;
        end
      end

      // ---- W
      if (w_q.size() == 0) begin
        s_axi_wvalid = 1'b0; s_axi_wdata = 32'hDEAD_BEEF; s_axi_wstrb = 4'hA;
      end else begin
        if (!w_armed) begin w_armed = 1'b1; w_cnt = w_q[0].dly; end
        if (w_cnt > 0) begin
          w_cnt--;
          s_axi_wvalid = 1'b0; s_axi_wdata = 32'hDEAD_BEEF; s_axi_wstrb = 4'hA;
        end else begin
          s_axi_wvalid = 1'b1; s_axi_wdata = w_q[0].data; s_axi_wstrb = w_q[0].strb;
        end
      end

      // ---- B
      if (b_q.size() == 0) begin
        s_axi_bready = 1'b0;
      end else begin
        if (!b_armed) begin b_armed = 1'b1; b_cnt = b_q[0].stall; end
        if (b_q[0].pre)         s_axi_bready = 1'b1;
        else if (!s_axi_bvalid) s_axi_bready = 1'b0;
        else if (b_cnt > 0)     begin b_cnt--; s_axi_bready = 1'b0; end
        else                    s_axi_bready = 1'b1;
      end

      // ---- AR
      if (ar_q.size() == 0) begin
        s_axi_arvalid = 1'b0; s_axi_araddr = 32'hDEAD_BEEF;
      end else begin
        if (!ar_armed) begin ar_armed = 1'b1; ar_cnt = ar_q[0].dly; end
        if (ar_cnt > 0) begin
          ar_cnt--;
          s_axi_arvalid = 1'b0; s_axi_araddr = 32'hDEAD_BEEF;
        end else begin
          s_axi_arvalid = 1'b1; s_axi_araddr = ar_q[0].addr;
        end
      end

      // ---- R
      if (r_q.size() == 0) begin
        s_axi_rready = 1'b0;
      end else begin
        if (!r_armed) begin r_armed = 1'b1; r_cnt = r_q[0].stall; end
        if (r_q[0].pre)         s_axi_rready = 1'b1;
        else if (!s_axi_rvalid) s_axi_rready = 1'b0;
        else if (r_cnt > 0)     begin r_cnt--; s_axi_rready = 1'b0; end
        else                    s_axi_rready = 1'b1;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 2. Cạnh lên: ghi nhận bắt tay (giá trị trước cạnh, cyc chưa tăng)
  // ---------------------------------------------------------------------------
  always @(posedge clk) begin : axil_sample
    if (rst_n) begin
      if (s_axi_awvalid && s_axi_awready && aw_q.size() > 0) begin
        void'(aw_q.pop_front());
        aw_armed = 1'b0; aw_done++; aw_hs_cyc = cyc;
      end
      if (s_axi_wvalid && s_axi_wready && w_q.size() > 0) begin
        void'(w_q.pop_front());
        w_armed = 1'b0; w_done++; w_hs_cyc = cyc;
      end
      if (s_axi_bvalid && s_axi_bready && b_q.size() > 0) begin
        void'(b_q.pop_front());
        b_armed = 1'b0; b_done++; b_hs_cyc = cyc;
        last_bresp = s_axi_bresp;
      end
      if (s_axi_arvalid && s_axi_arready && ar_q.size() > 0) begin
        void'(ar_q.pop_front());
        ar_armed = 1'b0; ar_done++; ar_hs_cyc = cyc;
      end
      if (s_axi_rvalid && s_axi_rready && r_q.size() > 0) begin
        void'(r_q.pop_front());
        r_armed = 1'b0; r_done++; r_hs_cyc = cyc;
        last_rdata = s_axi_rdata;
        last_rresp = s_axi_rresp;
      end
    end
  end

  // ---------------------------------------------------------------------------
  // 3. Bỏ mọi lệnh chưa xong (dùng khi reset): coi như đã xong để không task nào chờ mãi
  // ---------------------------------------------------------------------------
  task automatic axil_flush();
    aw_q.delete(); w_q.delete(); b_q.delete(); ar_q.delete(); r_q.delete();
    aw_armed = 1'b0; w_armed = 1'b0; b_armed = 1'b0; ar_armed = 1'b0; r_armed = 1'b0;
    aw_done = aw_issued; w_done = w_issued; b_done = b_issued; ar_done = ar_issued; r_done = r_issued;
  endtask
