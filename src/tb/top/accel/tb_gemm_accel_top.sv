// =============================================================================
// tb_gemm_accel_top.sv — testbench cấp top: toàn bộ RTL, không khối nào bị thay
// bằng mô hình. Chỉ có hai thứ ở ngoài DUT: firmware (master AXI4-Lite) và DRAM
// (slave AXI4). Descriptor nằm trong DRAM, nên DUT tự nạp chuỗi qua cổng của nó.
//
// Mỗi testcase là dữ liệu thuần (xem docs/verification/gemm_accel_top_vplan.md):
//   dram.hex  ảnh DRAM trước START   ref.hex  ảnh DRAM mong đợi   stim.txt  danh sách tác vụ
// Kết luận đúng/sai dựa trên: ảnh DRAM cuối bài, STATUS, DESC_DONE_CNT,
// ERR_DESC_ADDR, bốn bộ đếm PERF và tính hợp lệ của mọi burst AXI.
// =============================================================================
`timescale 1ns/1ps
module tb_gemm_accel_top #(
  parameter int PE_ARRAY_SIZE   = 8,
  parameter int MAX_BURST_BEATS = 16,
  parameter int STALL_LVL       = 2    // 0 … 3: mức chèn chờ của DRAM mô phỏng
);
  import gemm_pkg::*;

  localparam int P = PE_ARRAY_SIZE;

  logic clk = 0, rst_n = 0;
  always #5 clk = !clk;

  // ---- MMIO (AXI4-Lite) ----
  logic [31:0] s_axi_awaddr;
  logic        s_axi_awvalid, s_axi_awready;
  logic [31:0] s_axi_wdata;
  logic [3:0]  s_axi_wstrb;
  logic        s_axi_wvalid, s_axi_wready;
  logic [1:0]  s_axi_bresp;
  logic        s_axi_bvalid, s_axi_bready;
  logic [31:0] s_axi_araddr;
  logic        s_axi_arvalid, s_axi_arready;
  logic [31:0] s_axi_rdata;
  logic [1:0]  s_axi_rresp;
  logic        s_axi_rvalid, s_axi_rready;
  // ---- DRAM (AXI4) ----
  logic [31:0] m_axi_araddr;
  logic [7:0]  m_axi_arlen;
  logic [2:0]  m_axi_arsize;
  logic [1:0]  m_axi_arburst;
  logic        m_axi_arvalid, m_axi_arready;
  logic [31:0] m_axi_rdata;
  logic [1:0]  m_axi_rresp;
  logic        m_axi_rlast, m_axi_rvalid, m_axi_rready;
  logic [31:0] m_axi_awaddr;
  logic [7:0]  m_axi_awlen;
  logic [2:0]  m_axi_awsize;
  logic [1:0]  m_axi_awburst;
  logic        m_axi_awvalid, m_axi_awready;
  logic [31:0] m_axi_wdata;
  logic [3:0]  m_axi_wstrb;
  logic        m_axi_wlast, m_axi_wvalid, m_axi_wready;
  logic [1:0]  m_axi_bresp;
  logic        m_axi_bvalid, m_axi_bready;

  gemm_accel_top #(.PE_ARRAY_SIZE(PE_ARRAY_SIZE), .MAX_BURST_BEATS(MAX_BURST_BEATS)) dut (
    .clk, .rst_n,
    .s_axi_awaddr, .s_axi_awvalid, .s_axi_awready, .s_axi_wdata, .s_axi_wstrb, .s_axi_wvalid,
    .s_axi_wready, .s_axi_bresp, .s_axi_bvalid, .s_axi_bready, .s_axi_araddr, .s_axi_arvalid,
    .s_axi_arready, .s_axi_rdata, .s_axi_rresp, .s_axi_rvalid, .s_axi_rready,
    .m_axi_araddr, .m_axi_arlen, .m_axi_arsize, .m_axi_arburst, .m_axi_arvalid, .m_axi_arready,
    .m_axi_rdata, .m_axi_rresp, .m_axi_rlast, .m_axi_rvalid, .m_axi_rready,
    .m_axi_awaddr, .m_axi_awlen, .m_axi_awsize, .m_axi_awburst, .m_axi_awvalid, .m_axi_awready,
    .m_axi_wdata, .m_axi_wstrb, .m_axi_wlast, .m_axi_wvalid, .m_axi_wready,
    .m_axi_bresp, .m_axi_bvalid, .m_axi_bready
  );

  string tc_dir, stim_path;
  int    seed, task_num, cycle;

  `include "dram_slave.svh"

  // ---- quan sát pha để đo chồng pha và số chu kỳ BUSY ------------------------
  // Chỉ dùng cho số liệu và cho việc bắt đúng cạnh START/DONE; mọi phép kiểm
  // chức năng đều đi qua MMIO hoặc qua ảnh DRAM.
  wire obs_start = dut.start_pulse;
  wire obs_done  = dut.done_pulse;
  wire obs_err   = dut.err_pulse;
  wire obs_load  = dut.rd_busy;
  wire obs_comp  = dut.pe_busy;
  wire obs_store = dut.wr_busy;

  int  start_count, meas_total, run_start, ovl3, ovl2, pe_cycles;
  bit  running;

  always @(posedge clk) begin
    if (!rst_n) begin
      cycle <= 0;
      running <= 0;
    end else begin
      cycle <= cycle + 1;
      if (obs_start) begin
        start_count <= start_count + 1;
        run_start <= cycle;
        running <= 1;
      end
      if (running && (obs_done || obs_err)) begin
        meas_total <= cycle - run_start + 1;
        running <= 0;
      end
      if (running) begin
        if (obs_comp) pe_cycles <= pe_cycles + 1;
        if (obs_load && obs_comp && obs_store) ovl3 <= ovl3 + 1;
        else if ((obs_load && obs_comp) || (obs_comp && obs_store) ||
                 (obs_load && obs_store)) ovl2 <= ovl2 + 1;
      end
    end
  end

  `include "mmio.svh"
  `include "checker.svh"
  `include "driver.svh"
  `include "tc.sv"

  initial begin
`ifdef WAVES
    $dumpfile("waves.fst");
    $dumpvars(0, tb_gemm_accel_top);
`endif
    if (!$value$plusargs("TC_DIR=%s", tc_dir)) $fatal(1, "TEST FAILED: missing TC_DIR");
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;
    stim_path = {tc_dir, "/stim.txt"};
    s_axi_awvalid = 0;
    s_axi_wvalid  = 0;
    s_axi_wstrb   = 4'hf;
    s_axi_arvalid = 0;
    s_axi_bready  = 1;
    s_axi_rready  = 1;
    repeat (4) @(negedge clk);
    rst_n = 1;
    // gemm_reset_sync nhả reset sau hai chu kỳ: chờ trước lệnh MMIO đầu tiên.
    repeat (4) @(negedge clk);
    // Giá trị reset của HW_CONFIG (spec hệ thống mục 2.3, D-03) phải khớp P của TB.
    check_reg(REG_HW_CONFIG, {SPEC_VER, 8'h00, 8'(MAX_DIM), 8'(P)});
    check_reg(REG_STATUS, 32'h0);
    run_tc();
    $display("TEST PASSED (%s seed=%0d)", tc_dir, seed);
    $finish;
  end

  // Chốt chặn cuối: không testcase nào được chạy quá hạn.
  initial begin
    #40ms;
    $fatal(1, "TEST FAILED: TIMEOUT (simulation watchdog)");
  end
endmodule
