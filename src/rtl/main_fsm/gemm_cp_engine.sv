// Giữ cấu hình cho tới khi engine Ghi nhận job, kể cả khi kênh ghi bận.
module gemm_cp_engine (
  input logic clk, rst_n, o_soft_clr, cleanup, go_c, go_s, slot_v, c_free,
  input logic i_pe_busy, i_pe_done,
  input gemm_pkg::job_t slot,
  output gemm_pkg::job_t cp_job,
  output logic want_c, cp_hand, o_pe_start, o_comp_active, o_perf_comp,
  output logic [31:0] o_comp_dim, o_comp_qm0,
  output logic [4:0] o_comp_qshift,
  output logic o_comp_post_en, o_comp_relu_en,
  output logic o_comp_bank_a, o_comp_bank_b, o_comp_bank_bias, o_comp_bank_c
);
  typedef enum logic [2:0] {C_IDLE=3'b001, C_RUN=3'b010, C_HAND=3'b100} state_t;
  state_t state, ns;

  assign want_c = state == C_IDLE && slot_v && c_free && !i_pe_busy;
  assign cp_hand = state == C_HAND;
  assign o_comp_active = state == C_RUN;
  assign o_perf_comp = o_comp_active;
  assign o_comp_dim = {10'b0, cp_job.k, 2'b0, cp_job.n, 2'b0, cp_job.m};
  assign o_comp_post_en = cp_job.post;
  assign o_comp_relu_en = cp_job.relu;
  assign o_comp_qm0 = cp_job.qm0;
  assign o_comp_qshift = cp_job.qsh;
  assign o_comp_bank_a = cp_job.ba;
  assign o_comp_bank_b = cp_job.bb;
  assign o_comp_bank_bias = cp_job.bbias;
  assign o_comp_bank_c = cp_job.bc;

  always_comb begin
    ns = state;
    case (state)
      C_IDLE: if (go_c) ns = C_RUN;
      C_RUN:  if (i_pe_done) ns = C_HAND;
      C_HAND: if (go_s) ns = C_IDLE;
      default: ns = C_IDLE;
    endcase
    if (o_soft_clr || cleanup) ns = C_IDLE;
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= C_IDLE;
      o_pe_start <= 0;
    end else begin
      state <= ns;
      o_pe_start <= go_c;
    end
  end
  always_ff @(posedge clk) if (go_c) cp_job <= slot;

`ifdef SIM
  as09_compute: assert property (@(posedge clk) disable iff (!rst_n) $onehot(state));
  as08_dim: assert property (@(posedge clk) o_comp_dim[31:24] == 0);
  as08_config: assert property (@(posedge clk) disable iff (!rst_n)
    o_comp_active && !o_pe_start |-> $stable({o_comp_dim, o_comp_qm0, o_comp_qshift,
      o_comp_post_en, o_comp_relu_en, o_comp_bank_a, o_comp_bank_b, o_comp_bank_bias, o_comp_bank_c}));
`endif
endmodule
