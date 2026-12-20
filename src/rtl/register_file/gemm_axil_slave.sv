// =============================================================================
// gemm_axil_slave.sv — khối giao thức AXI4-Lite slave của Register File
// Spec : docs/modules/register_file/gemm_register_file_spec.pdf, mục 4 (Giao thức AXI4-Lite)
//
// Nhiệm vụ: chỉ lo bắt tay valid/ready, không biết thanh ghi nào là gì.
//   - Ghi : giữ AW và W (nhận theo thứ tự bất kỳ); khi đủ cả hai thì phát wr_fire
//           kèm địa chỉ/dữ liệu/strobe cho gemm_rf_regs, đồng thời đặt bvalid.
//   - Đọc : lấy rd_data (tổ hợp từ gemm_rf_regs theo rd_addr) chốt vào rdata ở cạnh bắt tay AR.
// Tối đa một lệnh ghi và một lệnh đọc đang xử lý. bresp/rresp luôn OKAY.
// =============================================================================
module gemm_axil_slave (
  input  logic        clk,
  input  logic        rst_n,
  // ---- AXI4-Lite slave
  input  logic [31:0] s_axi_awaddr,
  input  logic        s_axi_awvalid,
  output logic        s_axi_awready,
  input  logic [31:0] s_axi_wdata,
  input  logic [3:0]  s_axi_wstrb,
  input  logic        s_axi_wvalid,
  output logic        s_axi_wready,
  output logic [1:0]  s_axi_bresp,
  output logic        s_axi_bvalid,
  input  logic        s_axi_bready,
  input  logic [31:0] s_axi_araddr,
  input  logic        s_axi_arvalid,
  output logic        s_axi_arready,
  output logic [31:0] s_axi_rdata,
  output logic [1:0]  s_axi_rresp,
  output logic        s_axi_rvalid,
  input  logic        s_axi_rready,
  // ---- sang gemm_rf_regs: phía ghi
  output logic        wr_fire,     // 1 chu kỳ: lệnh ghi có hiệu lực ở cạnh clock cuối chu kỳ này
  output logic [9:0]  wr_addr,     // địa chỉ byte [11:2]
  output logic [31:0] wr_data,
  output logic [3:0]  wr_strb,
  // ---- sang/từ gemm_rf_regs: phía đọc
  output logic [9:0]  rd_addr,     // địa chỉ byte [11:2], tổ hợp từ s_axi_araddr
  input  logic [31:0] rd_data      // giá trị thanh ghi theo rd_addr (trạng thái đầu chu kỳ)
);

  // ---------------------------------------------------------------------------
  // Phía ghi
  // ---------------------------------------------------------------------------
  logic        aw_v, w_v;
  logic [9:0]  aw_addr;
  logic [31:0] w_data;
  logic [3:0]  w_strb;

  assign s_axi_awready = ~aw_v & ~s_axi_bvalid;
  assign s_axi_wready  = ~w_v  & ~s_axi_bvalid;
  assign wr_fire       = aw_v & w_v & ~s_axi_bvalid;

  assign wr_addr = aw_addr;
  assign wr_data = w_data;
  assign wr_strb = w_strb;

  // aw_v/w_v: đặt khi bắt tay, xóa khi wr_fire. Hai việc loại trừ nhau vì
  // ready = 0 khi cờ đang giữ lệnh, còn wr_fire chỉ xảy ra khi cờ đang giữ lệnh.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      aw_v         <= 1'b0;
      w_v          <= 1'b0;
      s_axi_bvalid <= 1'b0;
    end else begin
      if (wr_fire) begin
        aw_v         <= 1'b0;
        w_v          <= 1'b0;
        s_axi_bvalid <= 1'b1;
      end else begin
        if (s_axi_awvalid && s_axi_awready) aw_v <= 1'b1;
        if (s_axi_wvalid  && s_axi_wready)  w_v  <= 1'b1;
        if (s_axi_bvalid  && s_axi_bready)  s_axi_bvalid <= 1'b0;
      end
    end
  end

  // Payload chỉ chụp khi bắt tay; giá trị không ảnh hưởng trước khi cờ valid lên nên không cần reset.
  always_ff @(posedge clk) begin
    if (s_axi_awvalid && s_axi_awready) aw_addr <= s_axi_awaddr[11:2];
    if (s_axi_wvalid  && s_axi_wready) begin
      w_data <= s_axi_wdata;
      w_strb <= s_axi_wstrb;
    end
  end

  assign s_axi_bresp = 2'b00;

  // ---------------------------------------------------------------------------
  // Phía đọc
  // ---------------------------------------------------------------------------
  assign s_axi_arready = ~s_axi_rvalid;
  assign rd_addr       = s_axi_araddr[11:2];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s_axi_rvalid <= 1'b0;
      s_axi_rdata  <= 32'd0;
    end else begin
      if (s_axi_arvalid && s_axi_arready) begin
        s_axi_rvalid <= 1'b1;
        s_axi_rdata  <= rd_data;
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end

  assign s_axi_rresp = 2'b00;

  // Các bit địa chỉ không giải mã
  logic unused_ok;
  assign unused_ok = &{1'b0, s_axi_awaddr[31:12], s_axi_awaddr[1:0],
                             s_axi_araddr[31:12], s_axi_araddr[1:0]};

`ifdef SIM
  // ---------------------------------------------------------------------------
  // Assertion bắt buộc của spec về giao thức: AS-01, AS-02, AS-07
  // ---------------------------------------------------------------------------
  /* verilator lint_off SYNCASYNCNET */

  // AS-01: bvalid ∧ ¬bready -> bvalid ở chu kỳ sau
  p_as01: assert property (
    @(posedge clk) disable iff (!rst_n)
    (s_axi_bvalid && !s_axi_bready) |=> s_axi_bvalid
  ) else $error("TEST FAILED: [gemm_register_file AS-01] bvalid dropped before bready");

  // AS-02: rvalid ∧ ¬rready -> rvalid ở chu kỳ sau và rdata không đổi
  p_as02: assert property (
    @(posedge clk) disable iff (!rst_n)
    (s_axi_rvalid && !s_axi_rready) |=> (s_axi_rvalid && $stable(s_axi_rdata))
  ) else $error("TEST FAILED: [gemm_register_file AS-02] rvalid/rdata changed before rready");

  // AS-07: bresp = OKAY khi bvalid; rresp = OKAY khi rvalid
  p_as07: assert property (
    @(posedge clk) disable iff (!rst_n)
    (!s_axi_bvalid || s_axi_bresp == 2'b00) && (!s_axi_rvalid || s_axi_rresp == 2'b00)
  ) else $error("TEST FAILED: [gemm_register_file AS-07] response is not OKAY");

  /* verilator lint_on SYNCASYNCNET */
`endif

endmodule
