// =============================================================================
// gemm_dma_wr.sv — FSM kênh ghi DRAM (STORE_C)
// Spec: docs/modules/dma_engine/gemm_dma_engine_spec.pdf (mục 3.4)
// =============================================================================
module gemm_dma_wr #(
  parameter int WFIFO_DEPTH = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_soft_clr,
  // ---- Lệnh kênh ghi ----
  input  logic        i_wr_start,
  input  logic [31:0] i_wr_base,
  input  logic [5:0]  i_wr_rows,
  input  logic [5:0]  i_wr_rwords,
  input  logic [15:0] i_wr_stride,
  input  logic        i_wr_bank,
  input  logic        i_wr_abort,
  output logic        o_wr_busy,
  output logic        o_wr_done,
  output logic        o_wr_error,
  // ---- Giao tiếp gemm_dma_agen ----
  output logic        o_agen_load,
  input  logic        i_agen_has_burst,
  input  logic [31:0] i_agen_burst_addr,
  input  logic [8:0]  i_agen_burst_beats,
  output logic        o_agen_burst_next,
  output logic        o_agen_word_next,
  input  logic [9:0]  i_agen_spm_addr,
  // ---- Giao tiếp gemm_dma_wfifo ----
  output logic        o_wfifo_clr,
  output logic        o_wfifo_push,
  output logic [31:0] o_wfifo_din,
  output logic        o_wfifo_pop,
  input  logic [31:0] i_wfifo_head,
  input  logic        i_wfifo_empty,
  input  logic [2:0]  i_wfifo_cnt,
  // ---- Cổng đọc scratchpad (C) ----
  output logic        o_spm_rd_valid,
  output logic        o_spm_rd_bank,
  output logic [9:0]  o_spm_rd_addr,
  input  logic        i_spm_rd_ready,
  input  logic        i_spm_rd_rvalid,
  input  logic [31:0] i_spm_rd_rdata,
  // ---- AXI4 master kênh ghi (AW, W, B) ----
  output logic [31:0] m_axi_awaddr,
  output logic [7:0]  m_axi_awlen,
  output logic [2:0]  m_axi_awsize,
  output logic [1:0]  m_axi_awburst,
  output logic        m_axi_awvalid,
  input  logic        m_axi_awready,
  output logic [31:0] m_axi_wdata,
  output logic [3:0]  m_axi_wstrb,
  output logic        m_axi_wlast,
  output logic        m_axi_wvalid,
  input  logic        m_axi_wready,
  input  logic [1:0]  m_axi_bresp,
  input  logic        m_axi_bvalid,
  output logic        m_axi_bready
);

  localparam logic [3:0] WFIFO_DEPTH_4 = 4'(WFIFO_DEPTH);

  // ---- Trạng thái one-hot (5 flip-flop): WR_IDLE, WR_NEXT, WR_BURST, WR_RESP, WR_FIN ----
  typedef enum logic [4:0] {
    WR_IDLE  = 5'b00001,
    WR_NEXT  = 5'b00010,
    WR_BURST = 5'b00100,
    WR_RESP  = 5'b01000,
    WR_FIN   = 5'b10000
  } wr_state_e;

  wr_state_e   state;
  logic        bank;
  logic        err;
  logic        abort_seen;
  logic [31:0] awaddr;
  logic [7:0]  awlen;
  logic        aw_pend;
  logic [8:0]  w_left;
  logic [8:0]  rd_left;
  logic        inflight;

  logic cmd_invalid;
  logic wr_stop;
  logic spm_rd_fire;
  logic w_fire;
  logic aw_done_now;
  logic w_done_now;

  assign cmd_invalid = (i_wr_rows == 6'd0) || (i_wr_rwords == 6'd0) ||
                       (i_wr_stride[1:0] != 2'b00) || (i_wr_base[1:0] != 2'b00);

  assign wr_stop     = err || abort_seen || i_wr_abort || !i_agen_has_burst;
  assign spm_rd_fire = o_spm_rd_valid && i_spm_rd_ready;
  assign w_fire      = m_axi_wvalid && m_axi_wready;
  assign aw_done_now = !aw_pend || m_axi_awready;
  assign w_done_now  = (w_left == 9'd0) || (w_fire && (w_left == 9'd1));

  // ---- Thanh ghi dữ liệu địa chỉ AW (D-21: không có reset) ----
  always_ff @(posedge clk) begin
    if ((state == WR_NEXT) && !wr_stop) begin
      awaddr <= i_agen_burst_addr;
    end
  end

  // ---- FSM và thanh ghi điều khiển (D-21: có reset) ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state      <= WR_IDLE;
      bank       <= 1'b0;
      err        <= 1'b0;
      abort_seen <= 1'b0;
      awlen      <= 8'd0;
      aw_pend    <= 1'b0;
      w_left     <= 9'd0;
      rd_left    <= 9'd0;
      inflight   <= 1'b0;
    end else if (i_soft_clr) begin
      state      <= WR_IDLE;
      bank       <= 1'b0;
      err        <= 1'b0;
      abort_seen <= 1'b0;
      awlen      <= 8'd0;
      aw_pend    <= 1'b0;
      w_left     <= 9'd0;
      rd_left    <= 9'd0;
      inflight   <= 1'b0;
    end else begin
      inflight <= spm_rd_fire;

      if ((state != WR_IDLE) && i_wr_abort) begin
        abort_seen <= 1'b1;
      end

      unique case (state)
        WR_IDLE: begin
          if (i_wr_start) begin
            abort_seen <= 1'b0;
            if (cmd_invalid) begin
              err   <= 1'b1;
              state <= WR_FIN;
            end else begin
              bank  <= i_wr_bank;
              err   <= 1'b0;
              state <= WR_NEXT;
            end
          end
        end

        WR_NEXT: begin
          if (wr_stop) begin
            state <= WR_FIN;
          end else begin
            awlen   <= 8'(i_agen_burst_beats - 9'd1);
            aw_pend <= 1'b1;
            w_left  <= i_agen_burst_beats;
            rd_left <= i_agen_burst_beats;
            state   <= WR_BURST;
          end
        end

        WR_BURST: begin
          if (aw_pend && m_axi_awready) begin
            aw_pend <= 1'b0;
          end
          if (spm_rd_fire) begin
            rd_left <= rd_left - 9'd1;
          end
          if (w_fire) begin
            w_left <= w_left - 9'd1;
          end
          if (aw_done_now && w_done_now) begin
            state <= WR_RESP;
          end
        end

        WR_RESP: begin
          if (m_axi_bvalid) begin
            if (m_axi_bresp != 2'b00) begin
              err <= 1'b1;
            end
            state <= WR_NEXT;
          end
        end

        WR_FIN: begin
          abort_seen <= 1'b0;
          state      <= WR_IDLE;
        end

        default: begin
          state <= WR_IDLE;
        end
      endcase
    end
  end

  // ---- Điều khiển agen ----
  assign o_agen_load       = (state == WR_IDLE) && i_wr_start && !cmd_invalid;
  assign o_agen_burst_next = (state == WR_NEXT) && !wr_stop;
  assign o_agen_word_next  = spm_rd_fire;

  // ---- Điều khiển wfifo ----
  assign o_wfifo_clr  = i_soft_clr || ((state == WR_FIN) && (err || abort_seen));
  assign o_wfifo_push = i_spm_rd_rvalid;
  assign o_wfifo_din  = i_spm_rd_rdata;
  assign o_wfifo_pop  = w_fire;

  // ---- Trạng thái kênh ghi ----
  assign o_wr_busy  = (state != WR_IDLE);
  assign o_wr_done  = (state == WR_FIN) && !err;
  assign o_wr_error = (state == WR_FIN) && err;

  // ---- Đọc scratchpad theo credit (D-08) ----
  assign o_spm_rd_valid = (state == WR_BURST) && (rd_left > 9'd0) &&
                          (({1'b0, i_wfifo_cnt} + {3'd0, inflight}) < WFIFO_DEPTH_4);
  assign o_spm_rd_bank  = bank;
  assign o_spm_rd_addr  = i_agen_spm_addr;

  // ---- AXI4 AW, W, B ----
  assign m_axi_awaddr  = awaddr;
  assign m_axi_awlen   = awlen;
  assign m_axi_awsize  = 3'b010;
  assign m_axi_awburst = 2'b01;
  assign m_axi_awvalid = aw_pend;

  assign m_axi_wdata   = i_wfifo_head;
  assign m_axi_wstrb   = 4'b1111;
  assign m_axi_wlast   = (state == WR_BURST) && (w_left == 9'd1);
  assign m_axi_wvalid  = (state == WR_BURST) && !i_wfifo_empty && (w_left > 9'd0);

  assign m_axi_bready  = 1'b1;

  logic _unused_ok;
  assign _unused_ok = &{1'b0, i_wr_base[31:2], i_wr_stride[15:2], 1'b0};

endmodule
