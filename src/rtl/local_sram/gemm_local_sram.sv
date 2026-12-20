// =============================================================================
// gemm_local_sram.sv — scratchpad A / B / BIAS / C, 2 ping-pong banks per buffer
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf
// Submodules: gemm_spm_a, gemm_spm_b, gemm_spm_bias, gemm_spm_c (gemm_spm_ram)
//
// Every read has a fixed latency of 1 cycle, every write takes effect at the edge
// that ends the command cycle, no backpressure (D-28). Compute side uses bank
// i_comp_bank_X, DMA side the bank of its command; on a sub-bank where both select,
// DMA wins (D-12) and AS-02 reports the scheduling error.
// =============================================================================
module gemm_local_sram #(
  parameter int P = 8   // only 8; NB = 2 banks (D-04, D-09)
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_soft_clr,
  // ---- DMA write port
  input  logic              i_dw_valid,
  input  logic [1:0]        i_dw_buf,         // 0: A, 1: B, 2: BIAS
  input  logic              i_dw_bank,
  input  logic [9:0]        i_dw_addr,
  input  logic [31:0]       i_dw_data,
  output logic              o_dw_ready,
  // ---- DMA read port (C)
  input  logic              i_dr_valid,
  input  logic              i_dr_bank,
  input  logic [9:0]        i_dr_addr,
  output logic              o_dr_ready,
  output logic              o_dr_rvalid,
  output logic [31:0]       o_dr_rdata,
  // ---- compute banks (FSM)
  input  logic              i_comp_bank_a,
  input  logic              i_comp_bank_b,
  input  logic              i_comp_bank_bias,
  input  logic              i_comp_bank_c,
  input  logic              i_comp_active,    // assertions only
  // ---- A, B read (array)
  input  logic              i_a_rd_en,
  input  logic [4:0]        i_a_rd_row,
  input  logic [4:0]        i_a_rd_k,
  output logic [8*P-1:0]    o_a_rd_data,
  input  logic              i_b_rd_en,
  input  logic [4:0]        i_b_rd_k,
  input  logic [4:0]        i_b_rd_col,
  output logic [8*P-1:0]    o_b_rd_data,
  // ---- BIAS read, C write (VPU)
  input  logic              i_bias_rd_en,
  input  logic [4:0]        i_bias_rd_col,
  output logic [32*P-1:0]   o_bias_rd_data,
  input  logic              i_c_wr_en,
  input  logic              i_c_wr_fmt,       // 0: INT32, 1: INT8
  input  logic [4:0]        i_c_wr_row,
  input  logic [4:0]        i_c_wr_col,
  input  logic [32*P-1:0]   i_c_wr_data,
  input  logic [P-1:0]      i_c_wr_mask
);

// elaboration check: submodules are written for P = 8 only
if (P != 8) begin : g_p_check
  $error("gemm_local_sram: only P = 8 is supported");
end

localparam logic [1:0] BUF_A    = 2'd0;
localparam logic [1:0] BUF_B    = 2'd1;
localparam logic [1:0] BUF_BIAS = 2'd2;

// DMA write decoded per buffer
logic dw_a;
logic dw_b;
logic dw_bias;

// -----------------------------------------------------------------------------
// B1: no backpressure, DMA write buffer decode (i_dw_buf = 3 writes nothing, AS-01)
// -----------------------------------------------------------------------------
assign o_dw_ready = 1'b1;
assign o_dr_ready = 1'b1;

assign dw_a    = i_dw_valid && (i_dw_buf == BUF_A);
assign dw_b    = i_dw_valid && (i_dw_buf == BUF_B);
assign dw_bias = i_dw_valid && (i_dw_buf == BUF_BIAS);

// -----------------------------------------------------------------------------
// B2: buffers
// -----------------------------------------------------------------------------
gemm_spm_a u_a (
  .clk         (clk),
  .i_dw_valid  (dw_a),
  .i_dw_bank   (i_dw_bank),
  .i_dw_addr   (i_dw_addr[7:0]),
  .i_dw_data   (i_dw_data),
  .i_comp_bank (i_comp_bank_a),
  .i_rd_en     (i_a_rd_en),
  .i_rd_row    (i_a_rd_row),
  .i_rd_k      (i_a_rd_k),
  .o_rd_data   (o_a_rd_data)
);

gemm_spm_b u_b (
  .clk         (clk),
  .i_dw_valid  (dw_b),
  .i_dw_bank   (i_dw_bank),
  .i_dw_addr   (i_dw_addr[7:0]),
  .i_dw_data   (i_dw_data),
  .i_comp_bank (i_comp_bank_b),
  .i_rd_en     (i_b_rd_en),
  .i_rd_k      (i_b_rd_k),
  .i_rd_col    (i_b_rd_col),
  .o_rd_data   (o_b_rd_data)
);

gemm_spm_bias u_bias (
  .clk         (clk),
  .i_dw_valid  (dw_bias),
  .i_dw_bank   (i_dw_bank),
  .i_dw_addr   (i_dw_addr[4:0]),
  .i_dw_data   (i_dw_data),
  .i_comp_bank (i_comp_bank_bias),
  .i_rd_en     (i_bias_rd_en),
  .i_rd_col    (i_bias_rd_col),
  .o_rd_data   (o_bias_rd_data)
);

gemm_spm_c u_c (
  .clk         (clk),
  .i_dr_valid  (i_dr_valid),
  .i_dr_bank   (i_dr_bank),
  .i_dr_addr   (i_dr_addr),
  .o_dr_rdata  (o_dr_rdata),
  .i_comp_bank (i_comp_bank_c),
  .i_wr_en     (i_c_wr_en),
  .i_wr_fmt    (i_c_wr_fmt),
  .i_wr_row    (i_c_wr_row),
  .i_wr_col    (i_c_wr_col),
  .i_wr_data   (i_c_wr_data),
  .i_wr_mask   (i_c_wr_mask)
);

// -----------------------------------------------------------------------------
// B3: DMA read valid, the only state flop (D-21)
// -----------------------------------------------------------------------------
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    o_dr_rvalid <= 1'b0;
  end else if (i_soft_clr) begin
    o_dr_rvalid <= 1'b0;
  end else begin
    o_dr_rvalid <= i_dr_valid;
  end
end

// -----------------------------------------------------------------------------
// B4: assertions (simulation only)
// -----------------------------------------------------------------------------
`ifndef SYNTHESIS
// C sub-banks touched by the row write (INT32: mask[s]; INT8: {j0[4:3], w}, w = 0, 1)
logic [7:0] c_touch;
logic       conflict_sub;     // a sub-bank with dma_sel && cmp_sel
logic       conflict_bank;    // bank-level rule of AS-02

always_comb begin
  for (int s = 0; s < 8; s++) begin
    if (!i_c_wr_fmt) c_touch[s] = i_c_wr_mask[s];
    else             c_touch[s] = (2'(s / 2) == i_c_wr_col[4:3]) && (|i_c_wr_mask[4*(s % 2) +: 4]);
  end
end

assign conflict_sub  = (dw_a    && i_a_rd_en    && (i_dw_bank == i_comp_bank_a))    ||
                       (dw_b    && i_b_rd_en    && (i_dw_bank == i_comp_bank_b))    ||
                       (dw_bias && i_bias_rd_en && (i_dw_bank == i_comp_bank_bias)) ||
                       (i_dr_valid && i_c_wr_en && (i_dr_bank == i_comp_bank_c) && c_touch[i_dr_addr[2:0]]);
assign conflict_bank = (dw_a    && (i_dw_bank == i_comp_bank_a))                    ||
                       (dw_b    && (i_dw_bank == i_comp_bank_b))                    ||
                       (dw_bias && i_bias_rd_en && (i_dw_bank == i_comp_bank_bias)) ||
                       (i_dr_valid && (i_dr_bank == i_comp_bank_c));

// AS-01: valid DMA write buffer and address range
as01_dw_range: assert property (@(posedge clk) disable iff (!rst_n)
  i_dw_valid |-> (i_dw_buf != 2'd3) && (i_dw_addr < ((i_dw_buf == BUF_BIAS) ? 10'd32 : 10'd256)));
// AS-02: DMA and compute never meet on a sub-bank / bank while COMPUTE (D-12)
as02_sub_conflict: assert property (@(posedge clk) disable iff (!rst_n)
  i_comp_active |-> !conflict_sub);
as02_bank_conflict: assert property (@(posedge clk) disable iff (!rst_n)
  i_comp_active |-> !conflict_bank);
// AS-03: compute-side access only while COMPUTE
as03_comp_active: assert property (@(posedge clk) disable iff (!rst_n)
  (i_a_rd_en || i_b_rd_en || i_bias_rd_en || i_c_wr_en) |-> i_comp_active);
// AS-04: vector start row / column multiple of 8
as04_align: assert property (@(posedge clk) disable iff (!rst_n)
  (!i_a_rd_en    || i_a_rd_row[2:0] == 3'd0)    && (!i_b_rd_en || i_b_rd_col[2:0] == 3'd0) &&
  (!i_bias_rd_en || i_bias_rd_col[2:0] == 3'd0) && (!i_c_wr_en || i_c_wr_col[2:0] == 3'd0));
// AS-05: always ready; one rvalid the cycle after each accepted read
as05_ready: assert property (@(posedge clk) disable iff (!rst_n)
  o_dw_ready && o_dr_ready);
as05_rvalid: assert property (@(posedge clk) disable iff (!rst_n)
  1'b1 |=> (o_dr_rvalid == $past(i_dr_valid && !i_soft_clr)));
// AS-06: INT8 row write has zero upper data
as06_int8_upper: assert property (@(posedge clk) disable iff (!rst_n)
  (i_c_wr_en && i_c_wr_fmt) |-> (i_c_wr_data[32*P-1:64] == '0));
`endif

endmodule
