// =============================================================================
// gemm_dma_wfifo.sv — FIFO đồng bộ dữ liệu ghi DRAM, đầu ra thanh ghi head
// Spec: docs/modules/dma_engine/gemm_dma_engine_spec.pdf (bảng 5-4)
// =============================================================================
module gemm_dma_wfifo #(
  parameter int DEPTH = 4
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_clr,
  input  logic        i_push,
  input  logic [31:0] i_din,
  input  logic        i_pop,
  output logic [31:0] o_head,
  output logic        o_empty,
  output logic [2:0]  o_cnt
);

  localparam int PTR_W = $clog2(DEPTH);

  logic [31:0]      mem [0:DEPTH-1];
  logic [31:0]      head;
  logic [PTR_W-1:0] rd_ptr;
  logic [PTR_W-1:0] wr_ptr;
  logic [2:0]       cnt;

  // ---- Thanh ghi con trỏ và bộ đếm (D-21: có reset) ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_ptr <= '0;
      wr_ptr <= '0;
      cnt    <= 3'd0;
    end else if (i_clr) begin
      rd_ptr <= '0;
      wr_ptr <= '0;
      cnt    <= 3'd0;
    end else begin
      if (i_push) begin
        wr_ptr <= wr_ptr + 1'b1;
      end
      if (i_pop) begin
        rd_ptr <= rd_ptr + 1'b1;
      end
      if (i_push && !i_pop) begin
        cnt <= cnt + 3'd1;
      end else if (!i_push && i_pop) begin
        cnt <= cnt - 3'd1;
      end
    end
  end

  // ---- Thanh ghi dữ liệu FIFO và head (D-21: không có reset) ----
  always_ff @(posedge clk) begin
    if (i_push) begin
      mem[wr_ptr] <= i_din;
    end
    if ((cnt == 3'd0) && i_push) begin
      head <= i_din;
    end else if (i_pop) begin
      if ((cnt == 3'd1) && i_push) begin
        head <= i_din;
      end else if (cnt > 3'd1) begin
        head <= mem[rd_ptr + 1'b1];
      end
    end
  end

  assign o_head  = head;
  assign o_empty = (cnt == 3'd0);
  assign o_cnt   = cnt;

endmodule
