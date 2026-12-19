// Điều khiển chuỗi. Lỗi mới phải chặn cấp quyền ngay tại cạnh nhận lỗi.
module gemm_fsm_ctrl (
  input logic clk, rst_n, i_start_pulse, i_soft_req,
  input logic [31:0] i_cfg_desc_ptr,
  input logic rd_wait, rd_stop, cp_hand, wr_running, slot_v, o_comp_active,
  input logic [31:0] rd_idx, rd_addr, slot_idx, cp_idx, wr_idx, wr_addr,
  input logic [3:0] rd_fault,
  input logic wr_fault, last_done, want_r, want_c, want_s,
  output logic launch, cleanup, allow_r, go_r, go_c, go_s,
  output logic o_soft_clr, o_soft_busy, o_rd_abort, o_wr_abort,
  output logic o_done_pulse, o_err_pulse,
  output logic [3:0] o_err_code,
  output logic [31:0] o_err_desc_addr
);
  typedef enum logic [3:0] {
    T_IDLE=4'b0001, T_RUN=4'b0010, T_SOFT=4'b0100, T_CLR=4'b1000
  } state_t;
  state_t state, ns;
  logic err_v, blk_v, issue, bad_ptr, quiet_err, success;
  logic [31:0] err_idx, blk_idx, err_addr, blk_addr;
  logic [3:0] err_code, blk_code;

  assign launch = state == T_IDLE && i_start_pulse && !i_soft_req;
  assign bad_ptr = |i_cfg_desc_ptr[5:0];
  assign o_soft_clr = state == T_CLR;
  assign o_soft_busy = state == T_SOFT || o_soft_clr;
  assign o_rd_abort = state == T_SOFT && rd_wait;
  assign o_wr_abort = state == T_SOFT && wr_running;

  // STORE có thể lỗi sau khi đã phát hiện một descriptor sai ở phía đọc.
  always_comb begin
    blk_v = err_v;
    blk_idx = err_idx;
    blk_addr = err_addr;
    blk_code = err_code;
    if (rd_fault != gemm_pkg::ERR_NONE && (!err_v || rd_idx < err_idx)) begin
      blk_v = 1;
      blk_idx = rd_idx;
      blk_addr = rd_addr;
      blk_code = rd_fault;
    end
    if (wr_fault && (!blk_v || wr_idx < blk_idx)) begin
      blk_v = 1;
      blk_idx = wr_idx;
      blk_addr = wr_addr;
      blk_code = gemm_pkg::ERR_AXI_WR;
    end
  end

  assign issue = state == T_RUN && !i_soft_req;
  assign go_s = issue && want_s && (!blk_v || cp_idx < blk_idx);
  assign go_c = issue && want_c && (!blk_v || slot_idx < blk_idx);
  assign allow_r = issue && (!blk_v || rd_idx < blk_idx);
  assign go_r = allow_r && want_r;
  assign success = last_done && !blk_v;
  assign quiet_err = err_v && rd_stop && !o_comp_active && !wr_running &&
                     (!slot_v || slot_idx >= err_idx) && (!cp_hand || cp_idx >= err_idx);
  assign cleanup = issue && (success || quiet_err);

  always_comb begin
    ns = state;
    case (state)
      T_IDLE: if (i_soft_req) ns = T_CLR;
              else if (i_start_pulse) ns = T_RUN;
      T_RUN:  if (i_soft_req) ns = T_SOFT;
              else if (cleanup) ns = T_IDLE;
      T_SOFT: if (!rd_wait && !wr_running) ns = T_CLR;
      T_CLR:  ns = T_IDLE;
      default: ns = T_IDLE;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= T_IDLE;
      err_v <= 0;
      err_idx <= 0;
      err_code <= 0;
      err_addr <= 0;
      o_err_desc_addr <= 0;
      o_done_pulse <= 0;
      o_err_pulse <= 0;
      o_err_code <= 0;
    end else begin
      state <= ns;
      o_done_pulse <= cleanup && success;
      o_err_pulse <= cleanup && quiet_err;
      o_err_code <= cleanup && quiet_err ? err_code : gemm_pkg::ERR_NONE;
      if (o_soft_clr || launch) begin
        err_v <= launch && bad_ptr;
        err_idx <= 0;
        err_code <= launch && bad_ptr ? gemm_pkg::ERR_CFG : gemm_pkg::ERR_NONE;
        err_addr <= launch && bad_ptr ? i_cfg_desc_ptr : 0;
        o_err_desc_addr <= 0;
      end else if (issue) begin
        err_v <= blk_v;
        err_idx <= blk_idx;
        err_code <= blk_code;
        err_addr <= blk_addr;
        if (quiet_err) o_err_desc_addr <= err_addr;
      end
    end
  end

`ifdef SIM
  as09_task: assert property (@(posedge clk) disable iff (!rst_n) $onehot(state));
  as13_block: assert property (@(posedge clk) disable iff (!rst_n)
    blk_v |-> !(go_r && rd_idx >= blk_idx || go_c && slot_idx >= blk_idx ||
                go_s && cp_idx >= blk_idx));
  as14_last: assert property (@(posedge clk) disable iff (!rst_n)
    o_done_pulse |-> !err_v && $past(last_done));
`endif
endmodule
