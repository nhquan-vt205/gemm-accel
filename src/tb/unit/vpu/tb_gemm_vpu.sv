// =============================================================================
// tb_gemm_vpu.sv — Top-level Unit Testbench Harness cho gemm_vpu
//
// Cây phân cấp thư mục trong src/tb/unit/vpu/:
//   ├── env/
//   │   ├── vpu_tb_types.svh       : Trạng thái TB, PRNG, Log/Check, Struct giao dịch
//   │   └── vpu_tb_mem.svh         : Mô hình bộ nhớ BIAS SRAM, Buffer C SRAM & Log queues
//   ├── bfm/
//   │   └── vpu_tb_sram_bfm.svh    : BIAS SRAM Read BFM (trễ 1 chu kỳ) & C SRAM Write BFM
//   ├── sva/
//   │   ├── vpu_sva_checker.sv     : Module SVA Black-Box
//   │   ├── vpu_sva_trackers.svh   : Gương pipeline 4 tầng & bộ đếm Coverage
//   │   └── vpu_sva_rules.svh      : Concurrent Assertions (AS-01..AS-06, BB-01..BB-07)
//   ├── api/
//   │   ├── vpu_tb_driver.svh      : Reset, Soft Clear, Cấu hình & Driver luồng hàng
//   │   └── vpu_tb_scoreboard.svh  : Golden Reference (công thức spec) & Scoreboard C SRAM
//   └── default_tc/
//       └── tc.sv                  : Trình đọc testcase dữ liệu (stim.txt)
// =============================================================================
module tb_gemm_vpu;
  timeunit 1ns;
  timeprecision 1ps;

  parameter int CLK_HALF_NS = 5;
  parameter int P           = 8;
  parameter int MUL_STAGES  = gemm_pkg::VPU_MUL_STAGES;

  localparam int LAT = 3 + MUL_STAGES;

  // ---------------------------------------------------------------------------
  // 1. Tín hiệu kết nối DUT
  // ---------------------------------------------------------------------------
  logic              clk           = 1'b0;
  logic              rst_n         = 1'b0;
  logic              i_soft_clr    = 1'b0;

  logic              i_post_en     = 1'b0;
  logic              i_relu_en     = 1'b0;
  logic [31:0]       i_quant_m0    = 32'd0;
  logic [4:0]        i_quant_shift = 5'd0;

  logic              i_row_valid   = 1'b0;
  logic [4:0]        i_row_idx     = 5'd0;
  logic [4:0]        i_row_col     = 5'd0;
  logic [32*P-1:0]   i_row_data    = '0;
  logic [P-1:0]      i_row_mask    = '0;

  logic              o_bias_rd_en;
  logic [4:0]        o_bias_rd_col;
  logic [32*P-1:0]   i_bias_rd_data = '0;

  logic              o_c_wr_en;
  logic              o_c_wr_fmt;
  logic [4:0]        o_c_wr_row;
  logic [4:0]        o_c_wr_col;
  logic [32*P-1:0]   o_c_wr_data;
  logic [P-1:0]      o_c_wr_mask;

  // ---------------------------------------------------------------------------
  // 2. Khởi tạo DUT & Clock
  // ---------------------------------------------------------------------------
  gemm_vpu #(
    .P          (P),
    .MUL_STAGES (MUL_STAGES)
  ) dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .i_soft_clr     (i_soft_clr),
    .i_post_en      (i_post_en),
    .i_relu_en      (i_relu_en),
    .i_quant_m0     (i_quant_m0),
    .i_quant_shift  (i_quant_shift),
    .i_row_valid    (i_row_valid),
    .i_row_idx      (i_row_idx),
    .i_row_col      (i_row_col),
    .i_row_data     (i_row_data),
    .i_row_mask     (i_row_mask),
    .o_bias_rd_en   (o_bias_rd_en),
    .o_bias_rd_col  (o_bias_rd_col),
    .i_bias_rd_data (i_bias_rd_data),
    .o_c_wr_en      (o_c_wr_en),
    .o_c_wr_fmt     (o_c_wr_fmt),
    .o_c_wr_row     (o_c_wr_row),
    .o_c_wr_col     (o_c_wr_col),
    .o_c_wr_data    (o_c_wr_data),
    .o_c_wr_mask    (o_c_wr_mask)
  );

  always #(CLK_HALF_NS) clk = ~clk;

  // ---------------------------------------------------------------------------
  // 3. Môi trường cơ sở (env/) & SRAM BFM (bfm/)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "env/vpu_tb_types.svh"
  `include "env/vpu_tb_mem.svh"
  `include "bfm/vpu_tb_sram_bfm.svh"
  /* verilator tracing_on */

  // ---------------------------------------------------------------------------
  // 4. Black-box SVA Checker & Functional Coverage (sva/)
  // ---------------------------------------------------------------------------
  vpu_sva_checker #(
    .P          (P),
    .MUL_STAGES (MUL_STAGES)
  ) u_sva (
    .clk            (clk),
    .rst_n          (rst_n),
    .chk_en         (proto_chk_en),
    .i_soft_clr     (i_soft_clr),
    .i_post_en      (i_post_en),
    .i_relu_en      (i_relu_en),
    .i_quant_m0     (i_quant_m0),
    .i_quant_shift  (i_quant_shift),
    .i_row_valid    (i_row_valid),
    .i_row_idx      (i_row_idx),
    .i_row_col      (i_row_col),
    .i_row_data     (i_row_data),
    .i_row_mask     (i_row_mask),
    .o_bias_rd_en   (o_bias_rd_en),
    .o_bias_rd_col  (o_bias_rd_col),
    .i_bias_rd_data (i_bias_rd_data),
    .o_c_wr_en      (o_c_wr_en),
    .o_c_wr_fmt     (o_c_wr_fmt),
    .o_c_wr_row     (o_c_wr_row),
    .o_c_wr_col     (o_c_wr_col),
    .o_c_wr_data    (o_c_wr_data),
    .o_c_wr_mask    (o_c_wr_mask)
  );

  // ---------------------------------------------------------------------------
  // 5. Driver API, Scoreboard (api/) & Kịch bản Testcase (`tc.sv`)
  // ---------------------------------------------------------------------------
  /* verilator tracing_off */
  `include "api/vpu_tb_driver.svh"
  `include "api/vpu_tb_scoreboard.svh"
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
    $display("[TC] %s (P=%0d MUL_STAGES=%0d LAT=%0d SEED=%0d)", tc_id, P, MUL_STAGES, LAT, seed);

    bias_clear_all(BIAS_POISON);
    c_sram_clear(C_SENTINEL);
    clear_vpu_logs();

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
    $display("TEST FAILED: TIMEOUT vpu watchdog");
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
