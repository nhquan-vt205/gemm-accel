// =============================================================================
// gemm_dma_rd.sv — FSM kênh đọc DRAM (FETCH, LOAD_A, LOAD_B, LOAD_BIAS)
// Spec: docs/modules/dma_engine/gemm_dma_engine_spec.pdf (mục 3.3)
// =============================================================================
module gemm_dma_rd (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_soft_clr,
  // ---- Lệnh kênh đọc ----
  input  logic        i_rd_start,
  input  logic [1:0]  i_rd_dst,
  input  logic [31:0] i_rd_base,
  input  logic [5:0]  i_rd_rows,
  input  logic [5:0]  i_rd_rwords,
  input  logic [15:0] i_rd_stride,
  input  logic        i_rd_bank,
  input  logic        i_rd_abort,
  output logic        o_rd_busy,
  output logic        o_rd_done,
  output logic        o_rd_error,
  output logic        o_desc_valid,
  output logic [3:0]  o_desc_idx,
  output logic [31:0] o_desc_data,
  // ---- Giao tiếp gemm_dma_agen ----
  output logic        o_agen_load,
  input  logic        i_agen_has_burst,
  input  logic [31:0] i_agen_burst_addr,
  input  logic [8:0]  i_agen_burst_beats,
  output logic        o_agen_burst_next,
  output logic        o_agen_word_next,
  input  logic [9:0]  i_agen_spm_addr,
  input  logic [3:0]  i_agen_word_idx,
  // ---- Cổng ghi scratchpad (A, B, BIAS) ----
  output logic        o_spm_wr_valid,
  output logic [1:0]  o_spm_wr_buf,
  output logic        o_spm_wr_bank,
  output logic [9:0]  o_spm_wr_addr,
  output logic [31:0] o_spm_wr_data,
  input  logic        i_spm_wr_ready,
  // ---- AXI4 master kênh đọc (AR, R) ----
  output logic [31:0] m_axi_araddr,
  output logic [7:0]  m_axi_arlen,
  output logic [2:0]  m_axi_arsize,
  output logic [1:0]  m_axi_arburst,
  output logic        m_axi_arvalid,
  input  logic        m_axi_arready,
  input  logic [31:0] m_axi_rdata,
  input  logic [1:0]  m_axi_rresp,
  input  logic        m_axi_rlast,
  input  logic        m_axi_rvalid,
  output logic        m_axi_rready
);

  // ---- Trạng thái one-hot (4 flip-flop): RD_IDLE, RD_ADDR, RD_DATA, RD_FIN ----
  typedef enum logic [3:0] {
    RD_IDLE = 4'b0001,
    RD_ADDR = 4'b0010,
    RD_DATA = 4'b0100,
    RD_FIN  = 4'b1000
  } rd_state_e;

  rd_state_e  state;
  logic [1:0] dst;
  logic       bank;
  logic       err;
  logic       abort_seen;
  logic [8:0] exp;
  logic [8:0] got;

  logic       cmd_invalid;
  logic       r_fire;
  logic       in_burst;
  logic [8:0] got_next;
  logic       beat_err;

  assign cmd_invalid = (i_rd_rows == 6'd0) || (i_rd_rwords == 6'd0) ||
                       (i_rd_stride[1:0] != 2'b00) || (i_rd_base[1:0] != 2'b00);

  assign r_fire   = m_axi_rvalid && m_axi_rready;
  assign in_burst = (got < exp);
  assign got_next = in_burst ? (got + 9'd1) : exp;
  assign beat_err = (m_axi_rresp != 2'b00) ||
                    (m_axi_rlast && (got_next < exp)) ||
                    (!m_axi_rlast && (got_next == exp));

  // ---- FSM và thanh ghi điều khiển (D-21: có reset) ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= RD_IDLE;
      dst        <= 2'd0;
      bank       <= 1'b0;
      err        <= 1'b0;
      abort_seen <= 1'b0;
      exp        <= 9'd0;
      got        <= 9'd0;
    end else if (i_soft_clr) begin
      state      <= RD_IDLE;
      dst        <= 2'd0;
      bank       <= 1'b0;
      err        <= 1'b0;
      abort_seen <= 1'b0;
      exp        <= 9'd0;
      got        <= 9'd0;
    end else begin
      if ((state != RD_IDLE) && i_rd_abort) begin
        abort_seen <= 1'b1;
      end

      unique case (state)
        RD_IDLE: begin
          if (i_rd_start) begin
            abort_seen <= 1'b0;
            if (cmd_invalid) begin
              err   <= 1'b1;
              state <= RD_FIN;
            end else begin
              dst   <= i_rd_dst;
              bank  <= i_rd_bank;
              err   <= 1'b0;
              state <= RD_ADDR;
            end
          end
        end

        RD_ADDR: begin
          exp <= i_agen_burst_beats;
          got <= 9'd0;
          if (m_axi_arready) begin
            state <= RD_DATA;
          end
        end

        RD_DATA: begin
          if (r_fire) begin
            got <= got_next;
            if (beat_err) begin
              err <= 1'b1;
            end
            if (m_axi_rlast) begin
              if (i_agen_has_burst && !(err || beat_err) && !(abort_seen || i_rd_abort)) begin
                state <= RD_ADDR;
              end else begin
                state <= RD_FIN;
              end
            end
          end
        end

        RD_FIN: begin
          abort_seen <= 1'b0;
          state      <= RD_IDLE;
        end

        default: begin
          state <= RD_IDLE;
        end
      endcase
    end
  end

  // ---- Điều khiển agen ----
  assign o_agen_load       = (state == RD_IDLE) && i_rd_start && !cmd_invalid;
  assign o_agen_burst_next = (state == RD_ADDR) && m_axi_arready;
  assign o_agen_word_next  = (state == RD_DATA) && r_fire && in_burst;

  // ---- Trạng thái kênh đọc ----
  assign o_rd_busy  = (state != RD_IDLE);
  assign o_rd_done  = (state == RD_FIN) && !err;
  assign o_rd_error = (state == RD_FIN) && err;

  // ---- Đầu ra descriptor (FETCH: dst = 3) ----
  assign o_desc_valid = (state == RD_DATA) && r_fire && in_burst && (dst == 2'd3);
  assign o_desc_idx   = i_agen_word_idx;
  assign o_desc_data  = m_axi_rdata;

  // ---- Đầu ra ghi scratchpad (LOAD_A/B/BIAS: dst != 3) ----
  assign o_spm_wr_valid = (state == RD_DATA) && r_fire && in_burst && (dst != 2'd3);
  assign o_spm_wr_buf   = dst;
  assign o_spm_wr_bank  = bank;
  assign o_spm_wr_addr  = i_agen_spm_addr;
  assign o_spm_wr_data  = m_axi_rdata;

  // ---- AXI4 AR & R ----
  assign m_axi_araddr  = i_agen_burst_addr;
  assign m_axi_arlen   = 8'(i_agen_burst_beats - 9'd1);
  assign m_axi_arsize  = 3'b010;
  assign m_axi_arburst = 2'b01;
  assign m_axi_arvalid = (state == RD_ADDR);
  assign m_axi_rready  = (state == RD_DATA) && i_spm_wr_ready;

  logic _unused_ok;
  assign _unused_ok = &{1'b0, i_rd_base[31:2], i_rd_stride[15:2], 1'b0};

endmodule
