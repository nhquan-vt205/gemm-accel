// =============================================================================
// tb_gemm_register_file.sv — Top-level Unit Testbench Harness cho gemm_register_file
// (DUT gồm gemm_axil_slave + gemm_rf_regs + gemm_rf_perf; các module con được kiểm qua port của DUT)
//
// Cây phân cấp thư mục trong src/tb/unit/register_file/:
//   ├── env/
//   │   ├── rf_tb_types.svh        : Trạng thái TB, PRNG, Log/Check, bản đồ thanh ghi theo spec
//   │   └── rf_tb_model.svh        : Mô hình bộ đếm PERF suy từ port
//   ├── bfm/
//   │   └── rf_tb_axil_bfm.svh     : AXI4-Lite Master BFM (hàng đợi lệnh từng kênh, không fork)
//   ├── sva/
//   │   ├── rf_sva_checker.sv      : Module SVA Black-Box
//   │   ├── rf_sva_trackers.svh    : busy_flag / word đang đọc tái tạo từ port & bộ đếm Coverage
//   │   └── rf_sva_rules.svh       : Concurrent Assertions (AS-01..AS-10, BB-01..BB-06)
//   ├── api/
//   │   ├── rf_tb_driver.svh       : Reset, FSM giả (i_*), API AXI4-Lite
//   │   └── rf_tb_scoreboard.svh   : Đọc-và-so, luật giao diện slave -> regs (WB-01/02), kiểm cuối test
//   └── default_tc/
//       └── tc.sv                  : Bộ đọc stim.txt do model/gen/gen_register_file_tc.py sinh
// Testcase định nghĩa run_tc() trong src/tc/unit/register_file/TC_RF_xxx/tc.sv; TC random_sNNN chỉ có
// stim.txt + meta.json và dùng default_tc/tc.sv.
// =============================================================================
module tb_gemm_register_file;
  timeunit 1ns;
  timeprecision 1ps;

  parameter int CLK_HALF_NS = 5;
  parameter int P           = 8;

  // ---------------------------------------------------------------------------
  // 1. Tín hiệu kết nối DUT
  // ---------------------------------------------------------------------------
  logic        clk             = 1'b0;
  logic        rst_n           = 1'b0;
  logic        i_soft_clr      = 1'b0;

  logic [31:0] s_axi_awaddr    = 32'hDEAD_BEEF;
  logic        s_axi_awvalid   = 1'b0;
  logic        s_axi_awready;
  logic [31:0] s_axi_wdata     = 32'hDEAD_BEEF;
  logic [3:0]  s_axi_wstrb     = 4'hA;
  logic        s_axi_wvalid    = 1'b0;
  logic        s_axi_wready;
  logic [1:0]  s_axi_bresp;
  logic        s_axi_bvalid;
  logic        s_axi_bready    = 1'b0;
  logic [31:0] s_axi_araddr    = 32'hDEAD_BEEF;
  logic        s_axi_arvalid   = 1'b0;
  logic        s_axi_arready;
  logic [31:0] s_axi_rdata;
  logic [1:0]  s_axi_rresp;
  logic        s_axi_rvalid;
  logic        s_axi_rready    = 1'b0;

  logic        o_start_pulse;
  logic        o_soft_req;
  logic [31:0] o_cfg_desc_ptr;

  logic        i_soft_busy     = 1'b0;
  logic        i_done_pulse    = 1'b0;
  logic        i_err_pulse     = 1'b0;
  logic [3:0]  i_err_code      = 4'd0;
  logic        i_perf_load     = 1'b0;
  logic        i_perf_comp     = 1'b0;
  logic        i_perf_store    = 1'b0;
  logic [31:0] i_err_desc_addr = 32'd0;
  logic [31:0] i_desc_done_cnt = 32'd0;

  // ---------------------------------------------------------------------------
  // 2. Khởi tạo DUT & Clock
  // ---------------------------------------------------------------------------
  gemm_register_file #(
    .P (P)
  ) dut (
    .clk             (clk),
    .rst_n           (rst_n),
    .i_soft_clr      (i_soft_clr),
    .s_axi_awaddr    (s_axi_awaddr),
    .s_axi_awvalid   (s_axi_awvalid),
    .s_axi_awready   (s_axi_awready),
    .s_axi_wdata     (s_axi_wdata),
    .s_axi_wstrb     (s_axi_wstrb),
    .s_axi_wvalid    (s_axi_wvalid),
    .s_axi_wready    (s_axi_wready),
    .s_axi_bresp     (s_axi_bresp),
    .s_axi_bvalid    (s_axi_bvalid),
    .s_axi_bready    (s_axi_bready),
    .s_axi_araddr    (s_axi_araddr),
    .s_axi_arvalid   (s_axi_arvalid),
    .s_axi_arready   (s_axi_arready),
    .s_axi_rdata     (s_axi_rdata),
    .s_axi_rresp     (s_axi_rresp),
    .s_axi_rvalid    (s_axi_rvalid),
    .s_axi_rready    (s_axi_rready),
    .o_start_pulse   (o_start_pulse),
    .o_soft_req      (o_soft_req),
    .o_cfg_desc_ptr  (o_cfg_desc_ptr),
    .i_soft_busy     (i_soft_busy),
    .i_done_pulse    (i_done_pulse),
    .i_err_pulse     (i_err_pulse),
    .i_err_code      (i_err_code),
    .i_perf_load     (i_perf_load),
    .i_perf_comp     (i_perf_comp),
    .i_perf_store    (i_perf_store),
    .i_err_desc_addr (i_err_desc_addr),
    .i_desc_done_cnt (i_desc_done_cnt)
  );

  always #(CLK_HALF_NS) clk = ~clk;

  // ---------------------------------------------------------------------------
  // 3. Môi trường cơ sở (env/) & AXI4-Lite Master BFM (bfm/)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "env/rf_tb_types.svh"
  `include "env/rf_tb_model.svh"
  `include "bfm/rf_tb_axil_bfm.svh"
  /* verilator tracing_on */

  // ---------------------------------------------------------------------------
  // 4. Black-box SVA Checker & Functional Coverage (sva/)
  // ---------------------------------------------------------------------------
  rf_sva_checker u_sva (
    .clk            (clk),
    .rst_n          (rst_n),
    .chk_en         (proto_chk_en),
    .s_axi_awvalid  (s_axi_awvalid),
    .s_axi_awready  (s_axi_awready),
    .s_axi_wvalid   (s_axi_wvalid),
    .s_axi_wready   (s_axi_wready),
    .s_axi_bresp    (s_axi_bresp),
    .s_axi_bvalid   (s_axi_bvalid),
    .s_axi_bready   (s_axi_bready),
    .s_axi_araddr   (s_axi_araddr),
    .s_axi_arvalid  (s_axi_arvalid),
    .s_axi_arready  (s_axi_arready),
    .s_axi_rdata    (s_axi_rdata),
    .s_axi_rresp    (s_axi_rresp),
    .s_axi_rvalid   (s_axi_rvalid),
    .s_axi_rready   (s_axi_rready),
    .o_start_pulse  (o_start_pulse),
    .o_soft_req     (o_soft_req),
    .o_cfg_desc_ptr (o_cfg_desc_ptr),
    .i_soft_clr     (i_soft_clr),
    .i_soft_busy    (i_soft_busy),
    .i_done_pulse   (i_done_pulse),
    .i_err_pulse    (i_err_pulse)
  );

  // ---------------------------------------------------------------------------
  // 5. Driver API, Scoreboard (api/) & Kịch bản Testcase (`tc.sv`)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "api/rf_tb_driver.svh"
  `include "api/rf_tb_scoreboard.svh"
  `include "tc.sv"

  // ---------------------------------------------------------------------------
  // 6. Điểm vào mô phỏng (Main Entry), Watchdog & Xuất sóng (Waveform Dump)
  // ---------------------------------------------------------------------------
  initial begin
    int id_start;
    $timeformat(-9, 0, " ns", 0);
    if (CLK_HALF_NS < 5) $fatal(1, "TEST FAILED: CLK_HALF_NS must be >= 5");
    if (!$value$plusargs("TC_DIR=%s", tc_dir)) $fatal(1, "TEST FAILED: missing TC_DIR");
    if (!$value$plusargs("SEED=%d", seed)) seed = 1;

    rng_state = 32'h1357_9BDF ^ (32'(seed) * 32'h9E37_79B9);

    id_start = 0;
    for (int i = 0; i < tc_dir.len(); i++)
      if (tc_dir[i] == "/") id_start = i + 1;
    tc_id = tc_dir.substr(id_start, tc_dir.len() - 1);
    $display("[TC] %s (P=%0d SEED=%0d)", tc_id, P, seed);

    // reset đầu: giữ 3 cạnh clock rồi nhả giữa chu kỳ; sau đó mọi task chạy trên lưới posedge + 1 ns
    repeat (3) @(posedge clk);
    release_reset();

    run_tc();
    sb_final();

    u_sva.print_cov_summary();
    errors += u_sva.sva_errors;
    if (errors != 0 || checks == 0) begin
      $display("TEST FAILED: checks=%0d errors=%0d (sva_errors=%0d)", checks, errors, u_sva.sva_errors);
      $fatal(1, "checker failure");
    end
    $display("TEST PASSED (%s)", tc_id);
    $finish;
  end

  initial begin
    #20_000_000;
    $display("TEST FAILED: TIMEOUT register_file watchdog");
    $fatal(1, "watchdog");
  end
  /* verilator tracing_on */

  `ifdef WAVES
  initial begin
    $dumpfile("waves.fst");
    $dumpvars(0, dut);
  end
  `endif
endmodule
