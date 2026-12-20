`timescale 1ns/1ps
module tb_gemm_main_fsm;
  import gemm_pkg::*;
  logic clk = 0, rst_n = 0;
  always #5 clk = !clk;

  logic soft_clr;
  logic [31:0] s_axi_awaddr;
  logic s_axi_awvalid;
  logic s_axi_awready;
  logic [31:0] s_axi_wdata;
  logic [3:0] s_axi_wstrb;
  logic s_axi_wvalid;
  logic s_axi_wready;
  logic [1:0] s_axi_bresp;
  logic s_axi_bvalid;
  logic s_axi_bready;
  logic [31:0] s_axi_araddr;
  logic s_axi_arvalid;
  logic s_axi_arready;
  logic [31:0] s_axi_rdata;
  logic [1:0] s_axi_rresp;
  logic s_axi_rvalid;
  logic s_axi_rready;
  logic start_pulse;
  logic soft_req;
  logic [31:0] cfg_desc_ptr;
  logic soft_busy;
  logic done_pulse;
  logic err_pulse;
  logic [3:0] err_code;
  logic perf_load;
  logic perf_comp;
  logic perf_store;
  logic [31:0] err_desc_addr;
  logic [31:0] desc_done_cnt;
  logic rd_start;
  logic [1:0] rd_dst;
  logic [31:0] rd_base;
  logic [5:0] rd_rows;
  logic [5:0] rd_rwords;
  logic [15:0] rd_stride;
  logic rd_bank;
  logic rd_abort;
  logic rd_busy;
  logic rd_done;
  logic rd_error;
  logic desc_valid;
  logic [3:0] desc_idx;
  logic [31:0] desc_data;
  logic wr_start;
  logic wr_fmt;
  logic [31:0] wr_base;
  logic [5:0] wr_rows;
  logic [5:0] wr_rwords;
  logic [15:0] wr_stride;
  logic wr_bank;
  logic wr_abort;
  logic wr_busy;
  logic wr_done;
  logic wr_error;
  logic pe_start;
  logic pe_done;
  logic pe_busy;
  logic [31:0] comp_dim;
  logic comp_post_en;
  logic comp_relu_en;
  logic [31:0] comp_qm0;
  logic [4:0] comp_qshift;
  logic comp_bank_a;
  logic comp_bank_b;
  logic comp_bank_bias;
  logic comp_bank_c;
  logic comp_active;

  gemm_register_file u_regfile (
    .clk, .rst_n, .i_soft_clr(soft_clr),
    .s_axi_awaddr, .s_axi_awvalid, .s_axi_awready, .s_axi_wdata, .s_axi_wstrb, .s_axi_wvalid,
    .s_axi_wready, .s_axi_bresp, .s_axi_bvalid, .s_axi_bready, .s_axi_araddr, .s_axi_arvalid,
    .s_axi_arready, .s_axi_rdata, .s_axi_rresp, .s_axi_rvalid, .s_axi_rready,
    .o_start_pulse(start_pulse), .o_soft_req(soft_req), .o_cfg_desc_ptr(cfg_desc_ptr),
    .i_soft_busy(soft_busy), .i_done_pulse(done_pulse), .i_err_pulse(err_pulse), .i_err_code(err_code),
    .i_perf_load(perf_load), .i_perf_comp(perf_comp), .i_perf_store(perf_store),
    .i_err_desc_addr(err_desc_addr), .i_desc_done_cnt(desc_done_cnt)
  );

  gemm_main_fsm dut (
    .clk, .rst_n, .o_soft_clr(soft_clr), .o_soft_busy(soft_busy),
    .i_start_pulse(start_pulse), .i_soft_req(soft_req), .i_cfg_desc_ptr(cfg_desc_ptr),
    .o_done_pulse(done_pulse), .o_err_pulse(err_pulse), .o_err_code(err_code),
    .o_perf_load(perf_load), .o_perf_comp(perf_comp), .o_perf_store(perf_store),
    .o_err_desc_addr(err_desc_addr), .o_desc_done_cnt(desc_done_cnt),
    .o_rd_start(rd_start), .o_rd_dst(rd_dst), .o_rd_base(rd_base), .o_rd_rows(rd_rows),
    .o_rd_rwords(rd_rwords), .o_rd_stride(rd_stride), .o_rd_bank(rd_bank), .o_rd_abort(rd_abort),
    .i_rd_busy(rd_busy), .i_rd_done(rd_done), .i_rd_error(rd_error),
    .i_desc_valid(desc_valid), .i_desc_idx(desc_idx), .i_desc_data(desc_data),
    .o_wr_start(wr_start), .o_wr_fmt(wr_fmt), .o_wr_base(wr_base), .o_wr_rows(wr_rows),
    .o_wr_rwords(wr_rwords), .o_wr_stride(wr_stride), .o_wr_bank(wr_bank), .o_wr_abort(wr_abort),
    .i_wr_busy(wr_busy), .i_wr_done(wr_done), .i_wr_error(wr_error),
    .o_pe_start(pe_start), .i_pe_done(pe_done), .i_pe_busy(pe_busy),
    .o_comp_dim(comp_dim), .o_comp_post_en(comp_post_en), .o_comp_relu_en(comp_relu_en),
    .o_comp_qm0(comp_qm0), .o_comp_qshift(comp_qshift),
    .o_comp_bank_a(comp_bank_a), .o_comp_bank_b(comp_bank_b), .o_comp_bank_bias(comp_bank_bias),
    .o_comp_bank_c(comp_bank_c), .o_comp_active(comp_active)
  );

  string tc_dir, stim_path;
  int seed, trace_fd, task_num, cycle;
  int n, expected_count, code, fail_read, fail_write, soft_at, hold_write;
  logic [31:0] ptr, addr[7], d[7][16];
  logic expected_b[7], expected_bias[7];

  // Driver đổi tín hiệu ở cạnh xuống. BREADY/RREADY luôn sẵn sàng.
  task automatic write_reg(input logic [11:0] offset, input logic [31:0] value);
    s_axi_awaddr = {20'h60000, offset};
    s_axi_wdata = value;
    s_axi_awvalid = 1;
    s_axi_wvalid = 1;
    @(posedge clk);
    if (!(s_axi_awready && s_axi_wready)) $fatal(1,"TEST FAILED: AXI write not ready");
    @(negedge clk);
    s_axi_awvalid = 0;
    s_axi_wvalid = 0;
    @(negedge clk);
    if (!s_axi_bvalid || s_axi_bresp != 0) $fatal(1,"TEST FAILED: write response");
    @(negedge clk);
  endtask

  task automatic check_reg(input logic [11:0] offset, input logic [31:0] expected);
    s_axi_araddr = {20'h60000, offset};
    s_axi_arvalid = 1;
    @(posedge clk);
    if (!s_axi_arready) $fatal(1,"TEST FAILED: AXI read not ready");
    @(negedge clk);
    s_axi_arvalid = 0;
    if (!s_axi_rvalid || s_axi_rresp != 0 || s_axi_rdata !== expected)
      $fatal(1,"TEST FAILED: MMIO %h expected %h got %h", offset, expected, s_axi_rdata);
    @(negedge clk);
  endtask

  `include "responders.svh"
  `include "scoreboard.svh"
  `include "tc.sv"

  initial begin
`ifdef WAVES
    $dumpfile("waves.fst");
    $dumpvars(0, tb_gemm_main_fsm);
`endif
    if (!$value$plusargs("TC_DIR=%s",tc_dir)) $fatal(1,"TEST FAILED: missing TC_DIR");
    if (!$value$plusargs("SEED=%d",seed)) seed = 1;
    stim_path = {tc_dir, "/stim.txt"};
    trace_fd = $fopen("events.txt","w");
    if (trace_fd == 0) $fatal(1,"TEST FAILED: events.txt");
    s_axi_awvalid = 0;
    s_axi_wvalid = 0;
    s_axi_wstrb = 15;
    s_axi_arvalid = 0;
    s_axi_bready = 1;
    s_axi_rready = 1;
    repeat (4) @(negedge clk);
    rst_n = 1;
    run_tc();
    $fclose(trace_fd);
    $display("[COV] tasks=%0d done=%0d cfg=%0d load_err=%0d store_err=%0d fetch_err=%0d soft=%0d triple_cycles=%0d reuse_done=%0d",
      task_num, results[0], results[1], results[2], results[3], results[4], clears, triple, simultaneous_b);
    $display("TEST PASSED (%s seed=%0d)",tc_dir,seed);
    $finish;
  end
endmodule
