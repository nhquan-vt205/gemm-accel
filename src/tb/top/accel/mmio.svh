// =============================================================================
// mmio.svh — master AXI4-Lite phía firmware. Đổi tín hiệu ở cạnh xuống;
// BREADY và RREADY luôn sẵn sàng. Register File nhận lệnh trong một chu kỳ
// (spec hệ thống mục 2), nên driver không cần vòng chờ.
// =============================================================================

task automatic write_reg(input logic [11:0] offset, input logic [31:0] value);
  s_axi_awaddr  = {20'h60000, offset};
  s_axi_wdata   = value;
  s_axi_awvalid = 1;
  s_axi_wvalid  = 1;
  @(posedge clk);
  if (!(s_axi_awready && s_axi_wready)) $fatal(1, "TEST FAILED: AXI write not ready");
  @(negedge clk);
  s_axi_awvalid = 0;
  s_axi_wvalid  = 0;
  @(negedge clk);
  if (!s_axi_bvalid || s_axi_bresp != 0) $fatal(1, "TEST FAILED: write response");
  @(negedge clk);
endtask

task automatic read_reg(input logic [11:0] offset, output logic [31:0] value);
  s_axi_araddr  = {20'h60000, offset};
  s_axi_arvalid = 1;
  @(posedge clk);
  if (!s_axi_arready) $fatal(1, "TEST FAILED: AXI read not ready");
  @(negedge clk);
  s_axi_arvalid = 0;
  if (!s_axi_rvalid || s_axi_rresp != 0)
    $fatal(1, "TEST FAILED: read response off=%h cycle=%0d rvalid=%b rresp=%b",
           offset, cycle, s_axi_rvalid, s_axi_rresp);
  value = s_axi_rdata;
  @(negedge clk);
endtask

task automatic check_reg(input logic [11:0] offset, input logic [31:0] expected);
  logic [31:0] value;
  read_reg(offset, value);
  if (value !== expected)
    $fatal(1, "TEST FAILED: MMIO %h expected %h got %h", offset, expected, value);
endtask
