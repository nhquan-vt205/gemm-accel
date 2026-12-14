// =============================================================================
// tb_gemm_dma_engine.sv — Top-level Unit Testbench Harness cho gemm_dma_engine
//
// Cây phân cấp thư mục trong src/tb/unit/dma_engine/:
//   ├── env/
//   │   ├── dma_tb_types.svh       : Trạng thái TB, PRNG, Log/Check, Struct giao dịch
//   │   └── dma_tb_mem.svh         : Mô hình bộ nhớ DRAM, Scratchpad SRAM & Log queues
//   ├── bfm/
//   │   ├── dma_tb_axi_cfg.svh     : Cấu hình AXI Timing Profiles & Fault Injection
//   │   ├── dma_tb_axi_rd_bfm.svh  : AXI4 Slave BFM Kênh Đọc (AR + R)
//   │   ├── dma_tb_axi_wr_bfm.svh  : AXI4 Slave BFM Kênh Ghi (AW + W + B)
//   │   └── dma_tb_spm_bfm.svh     : Scratchpad SRAM BFM & Descriptor Monitor
//   ├── sva/
//   │   ├── dma_sva_checker.sv     : Module SVA Black-Box
//   │   ├── dma_sva_trackers.svh   : Thanh ghi phụ theo dõi giao thức & Coverage
//   │   └── dma_sva_rules.svh      : Concurrent Assertions (AS-01..AS-11, BB-01..BB-08)
//   ├── api/
//   │   ├── dma_tb_driver.svh      : Reset, Soft Clear, Phát lệnh & Chờ hoàn tất
//   │   └── dma_tb_scoreboard.svh  : Golden Reference & Scoreboard (run_rd/wr_and_check)
//   └── default_tc/
//       └── tc.sv                  : Trình đọc testcase dữ liệu (stim.txt)
// =============================================================================
module tb_gemm_dma_engine;
  timeunit 1ns;
  timeprecision 1ps;

  parameter int CLK_HALF_NS     = 5;
  parameter int MAX_BURST_BEATS = 16;

  localparam int WFIFO_DEPTH = 4;

  localparam logic [1:0] DST_A    = 2'd0;
  localparam logic [1:0] DST_B    = 2'd1;
  localparam logic [1:0] DST_BIAS = 2'd2;
  localparam logic [1:0] DST_DESC = 2'd3;

  localparam logic FMT_INT32 = 1'b0;
  localparam logic FMT_INT8  = 1'b1;

  localparam int AXI_FIXED = 0;
  localparam int AXI_RAND  = 1;

  // ---------------------------------------------------------------------------
  // 1. Tín hiệu kết nối DUT
  // ---------------------------------------------------------------------------
  logic        clk = 1'b0;
  logic        rst_n = 1'b0;
  logic        i_soft_clr = 1'b0;

  // Kênh lệnh đọc
  logic        i_rd_start  = 1'b0;
  logic [1:0]  i_rd_dst    = 2'd0;
  logic [31:0] i_rd_base   = 32'd0;
  logic [5:0]  i_rd_rows   = 6'd0;
  logic [5:0]  i_rd_rwords = 6'd0;
  logic [15:0] i_rd_stride = 16'd0;
  logic        i_rd_bank   = 1'b0;
  logic        i_rd_abort  = 1'b0;
  logic        o_rd_busy;
  logic        o_rd_done;
  logic        o_rd_error;
  logic        o_desc_valid;
  logic [3:0]  o_desc_idx;
  logic [31:0] o_desc_data;

  // Kênh lệnh ghi
  logic        i_wr_start  = 1'b0;
  logic        i_wr_fmt    = 1'b0;
  logic [31:0] i_wr_base   = 32'd0;
  logic [5:0]  i_wr_rows   = 6'd0;
  logic [5:0]  i_wr_rwords = 6'd0;
  logic [15:0] i_wr_stride = 16'd0;
  logic        i_wr_bank   = 1'b0;
  logic        i_wr_abort  = 1'b0;
  logic        o_wr_busy;
  logic        o_wr_done;
  logic        o_wr_error;

  // Cổng ghi scratchpad (A, B, BIAS)
  logic        o_spm_wr_valid;
  logic [1:0]  o_spm_wr_buf;
  logic        o_spm_wr_bank;
  logic [9:0]  o_spm_wr_addr;
  logic [31:0] o_spm_wr_data;
  logic        i_spm_wr_ready = 1'b1;

  // Cổng đọc scratchpad (C)
  logic        o_spm_rd_valid;
  logic        o_spm_rd_bank;
  logic [9:0]  o_spm_rd_addr;
  logic        i_spm_rd_ready  = 1'b1;
  logic        i_spm_rd_rvalid = 1'b0;
  logic [31:0] i_spm_rd_rdata  = 32'd0;

  // AXI4 master kênh đọc (AR, R)
  logic [31:0] m_axi_araddr;
  logic [7:0]  m_axi_arlen;
  logic [2:0]  m_axi_arsize;
  logic [1:0]  m_axi_arburst;
  logic        m_axi_arvalid;
  logic        m_axi_arready = 1'b1;
  logic [31:0] m_axi_rdata   = 32'd0;
  logic [1:0]  m_axi_rresp   = 2'b00;
  logic        m_axi_rlast   = 1'b0;
  logic        m_axi_rvalid  = 1'b0;
  logic        m_axi_rready;

  // AXI4 master kênh ghi (AW, W, B)
  logic [31:0] m_axi_awaddr;
  logic [7:0]  m_axi_awlen;
  logic [2:0]  m_axi_awsize;
  logic [1:0]  m_axi_awburst;
  logic        m_axi_awvalid;
  logic        m_axi_awready = 1'b1;
  logic [31:0] m_axi_wdata;
  logic [3:0]  m_axi_wstrb;
  logic        m_axi_wlast;
  logic        m_axi_wvalid;
  logic        m_axi_wready  = 1'b1;
  logic [1:0]  m_axi_bresp   = 2'b00;
  logic        m_axi_bvalid  = 1'b0;
  logic        m_axi_bready;

  // ---------------------------------------------------------------------------
  // 2. Khởi tạo DUT & Clock
  // ---------------------------------------------------------------------------
  gemm_dma_engine #(
    .MAX_BURST_BEATS(MAX_BURST_BEATS)
  ) dut (
    .clk             (clk),
    .rst_n           (rst_n),
    .i_soft_clr      (i_soft_clr),

    .i_rd_start      (i_rd_start),
    .i_rd_dst        (i_rd_dst),
    .i_rd_base       (i_rd_base),
    .i_rd_rows       (i_rd_rows),
    .i_rd_rwords     (i_rd_rwords),
    .i_rd_stride     (i_rd_stride),
    .i_rd_bank       (i_rd_bank),
    .i_rd_abort      (i_rd_abort),
    .o_rd_busy       (o_rd_busy),
    .o_rd_done       (o_rd_done),
    .o_rd_error      (o_rd_error),
    .o_desc_valid    (o_desc_valid),
    .o_desc_idx      (o_desc_idx),
    .o_desc_data     (o_desc_data),

    .i_wr_start      (i_wr_start),
    .i_wr_fmt        (i_wr_fmt),
    .i_wr_base       (i_wr_base),
    .i_wr_rows       (i_wr_rows),
    .i_wr_rwords     (i_wr_rwords),
    .i_wr_stride     (i_wr_stride),
    .i_wr_bank       (i_wr_bank),
    .i_wr_abort      (i_wr_abort),
    .o_wr_busy       (o_wr_busy),
    .o_wr_done       (o_wr_done),
    .o_wr_error      (o_wr_error),

    .o_spm_wr_valid  (o_spm_wr_valid),
    .o_spm_wr_buf    (o_spm_wr_buf),
    .o_spm_wr_bank   (o_spm_wr_bank),
    .o_spm_wr_addr   (o_spm_wr_addr),
    .o_spm_wr_data   (o_spm_wr_data),
    .i_spm_wr_ready  (i_spm_wr_ready),

    .o_spm_rd_valid  (o_spm_rd_valid),
    .o_spm_rd_bank   (o_spm_rd_bank),
    .o_spm_rd_addr   (o_spm_rd_addr),
    .i_spm_rd_ready  (i_spm_rd_ready),
    .i_spm_rd_rvalid (i_spm_rd_rvalid),
    .i_spm_rd_rdata  (i_spm_rd_rdata),

    .m_axi_araddr    (m_axi_araddr),
    .m_axi_arlen     (m_axi_arlen),
    .m_axi_arsize    (m_axi_arsize),
    .m_axi_arburst   (m_axi_arburst),
    .m_axi_arvalid   (m_axi_arvalid),
    .m_axi_arready   (m_axi_arready),
    .m_axi_rdata     (m_axi_rdata),
    .m_axi_rresp     (m_axi_rresp),
    .m_axi_rlast     (m_axi_rlast),
    .m_axi_rvalid    (m_axi_rvalid),
    .m_axi_rready    (m_axi_rready),

    .m_axi_awaddr    (m_axi_awaddr),
    .m_axi_awlen     (m_axi_awlen),
    .m_axi_awsize    (m_axi_awsize),
    .m_axi_awburst   (m_axi_awburst),
    .m_axi_awvalid   (m_axi_awvalid),
    .m_axi_awready   (m_axi_awready),
    .m_axi_wdata     (m_axi_wdata),
    .m_axi_wstrb     (m_axi_wstrb),
    .m_axi_wlast     (m_axi_wlast),
    .m_axi_wvalid    (m_axi_wvalid),
    .m_axi_wready    (m_axi_wready),
    .m_axi_bresp     (m_axi_bresp),
    .m_axi_bvalid    (m_axi_bvalid),
    .m_axi_bready    (m_axi_bready)
  );

  always #(CLK_HALF_NS) clk = ~clk;

  // ---------------------------------------------------------------------------
  // 3. Môi trường cơ sở (env/) & Bus Functional Models (bfm/)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "env/dma_tb_types.svh"
  `include "env/dma_tb_mem.svh"

  `include "bfm/dma_tb_axi_cfg.svh"
  `include "bfm/dma_tb_axi_rd_bfm.svh"
  `include "bfm/dma_tb_axi_wr_bfm.svh"
  `include "bfm/dma_tb_spm_bfm.svh"
  /* verilator tracing_on */

  // ---------------------------------------------------------------------------
  // 4. Black-box SVA Checker & Functional Coverage (sva/)
  // ---------------------------------------------------------------------------
  dma_sva_checker #(
    .MAX_BURST_BEATS (MAX_BURST_BEATS),
    .WFIFO_DEPTH     (WFIFO_DEPTH)
  ) u_sva (
    .clk             (clk),
    .rst_n           (rst_n),
    .chk_en          (proto_chk_en),
    .i_soft_clr      (i_soft_clr),

    .i_rd_start      (i_rd_start),
    .i_rd_dst        (i_rd_dst),
    .i_rd_base       (i_rd_base),
    .i_rd_rows       (i_rd_rows),
    .i_rd_rwords     (i_rd_rwords),
    .i_rd_stride     (i_rd_stride),
    .i_rd_bank       (i_rd_bank),
    .i_rd_abort      (i_rd_abort),
    .o_rd_busy       (o_rd_busy),
    .o_rd_done       (o_rd_done),
    .o_rd_error      (o_rd_error),
    .o_desc_valid    (o_desc_valid),
    .o_desc_idx      (o_desc_idx),
    .o_desc_data     (o_desc_data),

    .i_wr_start      (i_wr_start),
    .i_wr_fmt        (i_wr_fmt),
    .i_wr_base       (i_wr_base),
    .i_wr_rows       (i_wr_rows),
    .i_wr_rwords     (i_wr_rwords),
    .i_wr_stride     (i_wr_stride),
    .i_wr_bank       (i_wr_bank),
    .i_wr_abort      (i_wr_abort),
    .o_wr_busy       (o_wr_busy),
    .o_wr_done       (o_wr_done),
    .o_wr_error      (o_wr_error),

    .o_spm_wr_valid  (o_spm_wr_valid),
    .o_spm_wr_buf    (o_spm_wr_buf),
    .o_spm_wr_bank   (o_spm_wr_bank),
    .o_spm_wr_addr   (o_spm_wr_addr),
    .o_spm_wr_data   (o_spm_wr_data),
    .i_spm_wr_ready  (i_spm_wr_ready),

    .o_spm_rd_valid  (o_spm_rd_valid),
    .o_spm_rd_bank   (o_spm_rd_bank),
    .o_spm_rd_addr   (o_spm_rd_addr),
    .i_spm_rd_ready  (i_spm_rd_ready),
    .i_spm_rd_rvalid (i_spm_rd_rvalid),
    .i_spm_rd_rdata  (i_spm_rd_rdata),

    .m_axi_araddr    (m_axi_araddr),
    .m_axi_arlen     (m_axi_arlen),
    .m_axi_arsize    (m_axi_arsize),
    .m_axi_arburst   (m_axi_arburst),
    .m_axi_arvalid   (m_axi_arvalid),
    .m_axi_arready   (m_axi_arready),
    .m_axi_rdata     (m_axi_rdata),
    .m_axi_rresp     (m_axi_rresp),
    .m_axi_rlast     (m_axi_rlast),
    .m_axi_rvalid    (m_axi_rvalid),
    .m_axi_rready    (m_axi_rready),

    .m_axi_awaddr    (m_axi_awaddr),
    .m_axi_awlen     (m_axi_awlen),
    .m_axi_awsize    (m_axi_awsize),
    .m_axi_awburst   (m_axi_awburst),
    .m_axi_awvalid   (m_axi_awvalid),
    .m_axi_awready   (m_axi_awready),
    .m_axi_wdata     (m_axi_wdata),
    .m_axi_wstrb     (m_axi_wstrb),
    .m_axi_wlast     (m_axi_wlast),
    .m_axi_wvalid    (m_axi_wvalid),
    .m_axi_wready    (m_axi_wready),
    .m_axi_bresp     (m_axi_bresp),
    .m_axi_bvalid    (m_axi_bvalid),
    .m_axi_bready    (m_axi_bready)
  );

  // ---------------------------------------------------------------------------
  // 5. Driver API, Scoreboard (api/) & Kịch bản Testcase (`tc.sv`)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "api/dma_tb_driver.svh"
  `include "api/dma_tb_scoreboard.svh"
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

    rng_rd_state  = 32'h1357_9BDF ^ (32'(seed) * 32'h9E37_79B9);
    rng_wr_state  = 32'h2468_ACE0 ^ (32'(seed) * 32'h7F4A_7C15);
    rng_spm_state = 32'h51A7_C0DE ^ (32'(seed) * 32'h45D9_F3B1);

    id_start = 0;
    for (int i = 0; i < tc_dir.len(); i++)
      if (tc_dir[i] == "/") id_start = i + 1;
    tc_id = tc_dir.substr(id_start, tc_dir.len() - 1);
    $display("[TC] %s (MAX_BURST_BEATS=%0d SEED=%0d)", tc_id, MAX_BURST_BEATS, seed);

    spm_clear_all();
    dram_clear();
    clear_faults();
    set_axi_fixed(0, 0, 0, 0, 0, 0, 1'b0);

    run_tc();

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
    $display("TEST FAILED: TIMEOUT dma_engine watchdog");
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
