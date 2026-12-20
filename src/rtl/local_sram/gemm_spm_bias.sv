// =============================================================================
// gemm_spm_bias.sv — scratchpad buffer BIAS (2 banks x 8 sub-banks, 4 x 32 bit each)
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf, tables 5-1, 5-3, 6-5
//
// Logical word j[4:0]: sub-bank j[2:0], local j[4:3]. Each sub-bank is only 4 words
// deep, so it maps to a register file; the read stays synchronous (gemm_spm_ram).
// Vector read (j0): sub-bank c reads j0[4:3], lane c = sub-bank c.
// Port mux per sub-bank (D-12): en = dma_sel | cmp_sel, DMA wins.
// =============================================================================
module gemm_spm_bias (
  input  logic          clk,
  // ---- DMA write (buffer BIAS already decoded)
  input  logic          i_dw_valid,
  input  logic          i_dw_bank,
  input  logic [4:0]    i_dw_addr,
  input  logic [31:0]   i_dw_data,
  // ---- VPU read
  input  logic          i_comp_bank,
  input  logic          i_rd_en,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [4:0]    i_rd_col,     // j0 multiple of 8: [2:0] unused (AS-04)
  /* verilator lint_on UNUSEDSIGNAL */
  output logic [255:0]  o_rd_data
);

localparam int NB  = 2;
localparam int NS  = 8;
localparam int AW  = 2;               // 4 words per sub-bank

logic [AW-1:0] dma_addr;
logic [AW-1:0] cmp_addr;
logic [31:0]   rdata [NB][NS];

logic          bank_q;                // output select, loaded every cycle

// -----------------------------------------------------------------------------
// B1: local addresses
// -----------------------------------------------------------------------------
assign dma_addr = i_dw_addr[4:3];
assign cmp_addr = i_rd_col[4:3];

// -----------------------------------------------------------------------------
// B2: sub-bank register files with DMA / compute port mux
// -----------------------------------------------------------------------------
for (genvar b = 0; b < NB; b++) begin : g_bank
  for (genvar s = 0; s < NS; s++) begin : g_sub
    logic dma_sel;
    logic cmp_sel;

    assign dma_sel = i_dw_valid && (i_dw_bank == 1'(b)) && (i_dw_addr[2:0] == 3'(s));
    assign cmp_sel = i_rd_en && (i_comp_bank == 1'(b));

    gemm_spm_ram #(.DEPTH(4), .BE(1'b0)) u_ram (
      .clk     (clk),
      .i_en    (dma_sel || cmp_sel),
      .i_we    (dma_sel),
      .i_be    (4'hF),
      .i_addr  (dma_sel ? dma_addr : cmp_addr),
      .i_wdata (i_dw_data),
      .o_rdata (rdata[b][s])
    );
  end
end

// -----------------------------------------------------------------------------
// B3: output select register + bank mux
// -----------------------------------------------------------------------------
always_ff @(posedge clk) begin
  bank_q <= i_comp_bank;
end

always_comb begin
  for (int c = 0; c < NS; c++) begin
    o_rd_data[32*c +: 32] = rdata[bank_q][c];
  end
end

endmodule
