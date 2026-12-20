// Đọc tuần tự từng descriptor. Slot giữa Đọc và Tính chỉ có một phần tử.
module gemm_rd_engine (
  input logic clk, rst_n, o_soft_clr, launch, cleanup, allow_r, go_r, go_c,
  input logic [31:0] i_cfg_desc_ptr, o_desc_done_cnt,
  input logic i_rd_busy, i_rd_done, i_rd_error, i_desc_valid,
  input logic [3:0] i_desc_idx,
  input logic [31:0] i_desc_data,
  input logic nxt_a, nxt_b, nxt_bias, nxt_c, prev_b, bank_free,
  output logic want_r, rd_wait, rd_stop, slot_v, allocate, alloc_post, alloc_reuse,
  output logic [31:0] rd_idx, rd_addr,
  output logic [3:0] rd_fault,
  output logic [1:0] dst,
  output logic bank, reuse_b,
  output gemm_pkg::job_t slot,
  output logic o_rd_start, o_rd_bank, o_perf_load,
  output logic [1:0] o_rd_dst,
  output logic [31:0] o_rd_base,
  output logic [5:0] o_rd_rows, o_rd_rwords,
  output logic [15:0] o_rd_stride
);
  typedef enum logic [12:0] {
    R_IDLE=13'h001, R_START=13'h002, R_FETCH=13'h004, R_FWAIT=13'h008,
    R_CHECK=13'h010, R_WAITP=13'h020, R_LBIAS=13'h040, R_LA=13'h080,
    R_LB=13'h100, R_RB=13'h200, R_LWAIT=13'h400, R_PUSH=13'h800, R_STOP=13'h1000
  } state_t;
  state_t state, ns;
  logic [351:0] words;
  logic [11:0] prev_kn;
  logic valid, reserved_bad, push;
  gemm_pkg::job_t decoded, job;

  gemm_job_check u_chk (.*);

  assign rd_stop = state == R_STOP;
  assign rd_wait = state == R_FWAIT || state == R_LWAIT;
  assign o_perf_load = state == R_LWAIT;
  assign allocate = state == R_CHECK && valid && allow_r;
  assign alloc_post = decoded.post;
  assign alloc_reuse = decoded.reuse;
  assign push = state == R_PUSH && !slot_v && allow_r;
  assign reuse_b = state == R_RB && allow_r;
  assign want_r = !i_rd_busy && (state == R_FETCH ||
                  ((state == R_LBIAS || state == R_LA || state == R_LB) && bank_free));

  always_comb begin
    rd_fault = gemm_pkg::ERR_NONE;
    if (state == R_CHECK && !valid) rd_fault = gemm_pkg::ERR_CFG;
    if (state == R_FWAIT && i_rd_error) rd_fault = gemm_pkg::ERR_FETCH;
    if (state == R_LWAIT && i_rd_error) rd_fault = gemm_pkg::ERR_AXI_RD;
  end

  always_comb begin
    ns = state;
    case (state)
      R_IDLE: if (launch) begin
        if (i_cfg_desc_ptr[5:0] != 0) ns = R_STOP;
        else ns = R_START;
      end
      R_START: ns = R_FETCH;
      R_FETCH: if (go_r) ns = R_FWAIT;
      R_FWAIT: if (i_rd_error) ns = R_STOP;
               else if (i_rd_done) ns = R_CHECK;
      R_CHECK: ns = R_WAITP;
      R_WAITP: if (!job.waitp || o_desc_done_cnt == rd_idx) begin
        if (job.post) ns = R_LBIAS;
        else ns = R_LA;
      end
      R_LBIAS, R_LA, R_LB: if (go_r) ns = R_LWAIT;
      R_LWAIT: if (i_rd_error) ns = R_STOP;
               else if (i_rd_done) begin
                 case (o_rd_dst)
                   gemm_pkg::DST_BIAS: ns = R_LA;
                   gemm_pkg::DST_A: if (job.reuse) ns = R_RB;
                                    else ns = R_LB;
                   default: ns = R_PUSH;
                 endcase
               end
      R_RB: ns = R_PUSH;
      R_PUSH: if (push) begin
        if (job.last) ns = R_STOP;
        else ns = R_FETCH;
      end
      R_STOP: ns = R_STOP;
      default: ns = R_IDLE;
    endcase
    // Một lệnh đã phát phải nhận done/error kể cả khi bị chặn hoặc abort.
    if (state != R_IDLE && !allow_r && (!rd_wait || i_rd_done || i_rd_error))
      ns = R_STOP;
    if (cleanup || o_soft_clr) ns = R_IDLE;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state <= R_IDLE;
      slot_v <= 0;
      o_rd_start <= 0;
      rd_idx <= 0;
      rd_addr <= 0;
      prev_kn <= 0;
      reserved_bad <= 0;
    end else begin
      state <= ns;
      o_rd_start <= go_r;
      if (cleanup || o_soft_clr || go_c) slot_v <= 0;
      else if (push) slot_v <= 1;
      if (o_soft_clr || launch) begin
        rd_idx <= 0;
        rd_addr <= launch ? i_cfg_desc_ptr : 0;
        prev_kn <= 0;
      end else if (push && !job.last) begin
        rd_idx <= rd_idx + 1;
        rd_addr <= job.next;
        prev_kn <= {job.k, job.n};
      end
      if (o_soft_clr || (go_r && state == R_FETCH)) reserved_bad <= 0;
      else if (state == R_FWAIT && i_desc_valid && i_desc_idx >= 12 && |i_desc_data)
        reserved_bad <= 1;
    end
  end

  // Không reset dữ liệu. Chỉ sử dụng khi đã nhận FETCH thành công hoặc slot_v.
  always_ff @(posedge clk) begin
    if (state == R_FWAIT && i_desc_valid && i_desc_idx <= 10)
      words[i_desc_idx*32 +: 32] <= i_desc_data;
    if (allocate) job <= decoded;
    if (push) slot <= job;
  end

  always_comb begin
    case (state)
      R_LBIAS:    begin dst = gemm_pkg::DST_BIAS; bank = job.bbias; end
      R_LA:       begin dst = gemm_pkg::DST_A;    bank = job.ba;    end
      R_LB, R_RB: begin dst = gemm_pkg::DST_B;    bank = job.bb;    end
      default:    begin dst = gemm_pkg::DST_DESC; bank = 0;        end
    endcase
  end

  always_ff @(posedge clk) begin
    if (go_r) begin
      o_rd_dst <= dst;
      o_rd_bank <= bank;
      case (dst)
        gemm_pkg::DST_A: begin
          o_rd_base <= job.a;
          o_rd_rows <= job.m;
          o_rd_rwords <= job.k >> 2;
          o_rd_stride <= job.lda;
        end
        gemm_pkg::DST_B: begin
          o_rd_base <= job.b;
          o_rd_rows <= job.k;
          o_rd_rwords <= job.n >> 2;
          o_rd_stride <= job.ldb;
        end
        gemm_pkg::DST_BIAS: begin
          o_rd_base <= job.bias;
          o_rd_rows <= 1;
          o_rd_rwords <= job.n;
          o_rd_stride <= {8'b0, job.n, 2'b0};
        end
        default: begin
          o_rd_base <= rd_addr;
          o_rd_rows <= 1;
          o_rd_rwords <= 16;
          o_rd_stride <= 64;
        end
      endcase
    end
  end
`ifdef SIM
  as09_read: assert property (@(posedge clk) disable iff (!rst_n) $onehot(state));
`endif
endmodule
