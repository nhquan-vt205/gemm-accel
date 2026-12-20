// Chốt riêng các trường STORE_C cần dùng để nhả engine Tính ngay ở go_s.
module gemm_wr_engine (
  input logic clk, rst_n, o_soft_clr, o_soft_busy, i_soft_req, launch, cleanup,
  input logic cp_hand, go_s, i_wr_busy, i_wr_done, i_wr_error,
  input logic [31:0] cp_idx, cp_addr, cp_base,
  input logic [5:0] cp_m, cp_n,
  input logic [15:0] cp_ldc,
  input logic cp_last, cp_post, cp_bc,
  output logic want_s, wr_running, wr_fault, last_done,
  output logic [31:0] wr_idx, wr_addr, o_desc_done_cnt,
  output logic o_wr_start, o_wr_fmt, o_wr_bank, o_perf_store,
  output logic [31:0] o_wr_base,
  output logic [5:0] o_wr_rows, o_wr_rwords,
  output logic [15:0] o_wr_stride
);
  typedef enum logic [1:0] {S_IDLE=2'b01, S_RUN=2'b10} state_t;
  state_t state, ns;
  logic last, commit_store;

  assign want_s = state == S_IDLE && cp_hand && !i_wr_busy;
  assign wr_running = state == S_RUN;
  assign o_perf_store = wr_running;
  assign wr_fault = wr_running && i_wr_error;
  assign commit_store = wr_running && i_wr_done && !o_soft_busy && !i_soft_req;
  assign last_done = commit_store && last;

  always_comb begin
    ns = state;
    case (state)
      S_IDLE: if (go_s) ns = S_RUN;
      S_RUN:  if (i_wr_done || i_wr_error) ns = S_IDLE;
      default: ns = S_IDLE;
    endcase
    if (o_soft_clr || cleanup) ns = S_IDLE;
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= S_IDLE;
      o_wr_start <= 0;
      o_desc_done_cnt <= 0;
    end else begin
      state <= ns;
      o_wr_start <= go_s;
      if (launch || o_soft_clr) o_desc_done_cnt <= 0;
      else if (commit_store) o_desc_done_cnt <= o_desc_done_cnt + 1;
    end
  end
  always_ff @(posedge clk) begin
    if (go_s) begin
      wr_idx <= cp_idx;
      wr_addr <= cp_addr;
      last <= cp_last;
      o_wr_base <= cp_base;
      o_wr_bank <= cp_bc;
      o_wr_fmt <= cp_post;
      o_wr_rows <= cp_m;
      o_wr_rwords <= cp_post ? cp_n >> 2 : cp_n;
      o_wr_stride <= cp_ldc;
    end
  end
`ifdef SIM
  as06_order: assert property (@(posedge clk) disable iff (!rst_n)
    o_wr_start |-> wr_idx == o_desc_done_cnt);
  as09_store: assert property (@(posedge clk) disable iff (!rst_n) $onehot(state));
`endif
endmodule
