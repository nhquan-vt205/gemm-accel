// Điều phối chuỗi descriptor theo docs/modules/main_fsm/latex/main.tex
module gemm_main_fsm #(
  parameter int P = 8   // chỉ nhận 8 (D-04); NB = 2 là localparam (D-09)
) (
  input  logic              clk,
  input  logic              rst_n,
  output logic              o_soft_clr,
  output logic              o_soft_busy,
  // ---- Register File -> FSM
  input  logic              i_start_pulse,
  input  logic              i_soft_req,
  input  logic [31:0]       i_cfg_desc_ptr,
  // ---- FSM -> Register File
  output logic              o_done_pulse,
  output logic              o_err_pulse,
  output logic [3:0]        o_err_code,
  output logic              o_perf_load,
  output logic              o_perf_comp,
  output logic              o_perf_store,
  output logic [31:0]       o_err_desc_addr,
  output logic [31:0]       o_desc_done_cnt,
  // ---- Lệnh kênh đọc DMA
  output logic              o_rd_start,
  output logic [1:0]        o_rd_dst,
  output logic [31:0]       o_rd_base,
  output logic [5:0]        o_rd_rows,
  output logic [5:0]        o_rd_rwords,
  output logic [15:0]       o_rd_stride,
  output logic              o_rd_bank,
  output logic              o_rd_abort,
  input  logic              i_rd_busy,
  input  logic              i_rd_done,
  input  logic              i_rd_error,
  input  logic              i_desc_valid,
  input  logic [3:0]        i_desc_idx,
  input  logic [31:0]       i_desc_data,
  // ---- Lệnh kênh ghi DMA
  output logic              o_wr_start,
  output logic              o_wr_fmt,
  output logic [31:0]       o_wr_base,
  output logic [5:0]        o_wr_rows,
  output logic [5:0]        o_wr_rwords,
  output logic [15:0]       o_wr_stride,
  output logic              o_wr_bank,
  output logic              o_wr_abort,
  input  logic              i_wr_busy,
  input  logic              i_wr_done,
  input  logic              i_wr_error,
  // ---- Array, VPU, scratchpad phía tính
  output logic              o_pe_start,
  input  logic              i_pe_done,
  input  logic              i_pe_busy,
  output logic [31:0]       o_comp_dim,
  output logic              o_comp_post_en,
  output logic              o_comp_relu_en,
  output logic [31:0]       o_comp_qm0,
  output logic [4:0]        o_comp_qshift,
  output logic              o_comp_bank_a,
  output logic              o_comp_bank_b,
  output logic              o_comp_bank_bias,
  output logic              o_comp_bank_c,
  output logic              o_comp_active
);

  gemm_pkg::job_t slot;
  // Chỉ chuyển các trường phục vụ ghi và xử lý lỗi sang engine Ghi.
  /* verilator lint_off UNUSEDSIGNAL */
  gemm_pkg::job_t cp_job;
  /* verilator lint_on UNUSEDSIGNAL */
  logic launch, cleanup, allow_r, want_r, want_c, want_s, go_r, go_c, go_s;
  logic rd_wait, rd_stop, slot_v, cp_hand, wr_running, wr_fault, last_done;
  logic [31:0] rd_idx, rd_addr, wr_idx, wr_addr;
  logic [3:0] rd_fault;
  logic allocate, alloc_post, alloc_reuse, reuse_b;
  logic nxt_a, nxt_b, nxt_bias, nxt_c, prev_b, bank_free, c_free, bank;
  logic [1:0] dst;

  gemm_fsm_ctrl u_ctrl (.slot_idx(slot.idx), .cp_idx(cp_job.idx), .*);
  gemm_rd_engine u_rd (.*);
  gemm_cp_engine u_cp (.*);
  gemm_wr_engine u_wr (
    .cp_idx(cp_job.idx), .cp_addr(cp_job.daddr), .cp_last(cp_job.last),
    .cp_base(cp_job.c), .cp_m(cp_job.m), .cp_n(cp_job.n), .cp_ldc(cp_job.ldc),
    .cp_post(cp_job.post), .cp_bc(cp_job.bc), .*
  );
  gemm_bank_sb u_sb (.slot_c(slot.bc), .*);

  if (P != 8) begin : g_bad_p
    initial $error("Main FSM requires P=8");
  end
`ifdef SIM
  // Mỗi tác vụ chỉ trả một kết quả. Soft clear hủy cả lệnh PE đang chờ.
  logic pending, pe_pending;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      pending <= 0;
      pe_pending <= 0;
    end else begin
      if (o_soft_clr || o_done_pulse || o_err_pulse) pending <= 0;
      else if (launch) pending <= 1;
      if (o_soft_clr || i_pe_done) pe_pending <= 0;
      else if (o_pe_start) pe_pending <= 1;
    end
  end
  as01_read: assert property (@(posedge clk) disable iff (!rst_n) o_rd_start |-> !i_rd_busy);
  as01_write: assert property (@(posedge clk) disable iff (!rst_n) o_wr_start |-> !i_wr_busy);
  as02_start: assert property (@(posedge clk) disable iff (!rst_n)
    o_pe_start |-> !i_pe_busy && !pe_pending);
  as02_done: assert property (@(posedge clk) disable iff (!rst_n) i_pe_done |-> pe_pending);
  as02_busy: assert property (@(posedge clk) disable iff (!rst_n) pe_pending |-> i_pe_busy);
  // AS-04 độc lập với rcnt. C_HAND đã nhả đầu vào ở cạnh pe_done.
  as04_slot: assert property (@(posedge clk) disable iff (!rst_n)
    o_rd_start && slot_v |-> !((o_rd_dst == gemm_pkg::DST_A && o_rd_bank == slot.ba) ||
      (o_rd_dst == gemm_pkg::DST_B && o_rd_bank == slot.bb) ||
      (o_rd_dst == gemm_pkg::DST_BIAS && slot.post && o_rd_bank == slot.bbias)));
  as04_running: assert property (@(posedge clk) disable iff (!rst_n)
    o_rd_start && o_comp_active |-> !((o_rd_dst == gemm_pkg::DST_A && o_rd_bank == o_comp_bank_a) ||
      (o_rd_dst == gemm_pkg::DST_B && o_rd_bank == o_comp_bank_b) ||
      (o_rd_dst == gemm_pkg::DST_BIAS && o_comp_post_en && o_rd_bank == o_comp_bank_bias)));
  as07_result: assert property (@(posedge clk) disable iff (!rst_n)
    (o_done_pulse || o_err_pulse) |-> pending && !(o_done_pulse && o_err_pulse));
  as10_code: assert property (@(posedge clk) disable iff (!rst_n)
    o_err_pulse |-> o_err_code inside {[1:4]});
  as11_drain: assert property (@(posedge clk) disable iff (!rst_n)
    o_soft_clr |-> !i_rd_busy && !i_wr_busy);
  as11_width: assert property (@(posedge clk) disable iff (!rst_n) o_soft_clr |=> !o_soft_clr);
  as12_inhibit: assert property (@(posedge clk) disable iff (!rst_n)
    o_soft_busy |-> !(o_rd_start || o_wr_start || o_pe_start));
  as15_idle: assert property (@(posedge clk) disable iff (!rst_n)
    u_ctrl.state[0] |-> u_rd.state[0] && u_cp.state[0] && u_wr.state[0] && !slot_v);
`endif
endmodule
