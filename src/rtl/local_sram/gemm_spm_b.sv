// =============================================================================
// gemm_spm_b.sv — scratchpad buffer B (2 banks x 2 sub-banks, 128 x 32 bit each)
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf, tables 5-1, 5-3, 6-4
//
// Logical word a = {k[4:0], jw[2:0]}: sub-bank jw[0] = a[0], local a[7:1].
// Vector read (k, j0): sub-bank s reads {k, j0[4:3]}, lane c = byte c%4 of sub-bank c/4.
// Port mux per sub-bank (D-12): en = dma_sel | cmp_sel, DMA wins.
// =============================================================================
module gemm_spm_b (
  input  logic          clk,
  // ---- DMA write (buffer B already decoded)
  input  logic          i_dw_valid,
  input  logic          i_dw_bank,
  input  logic [7:0]    i_dw_addr,
  input  logic [31:0]   i_dw_data,
  // ---- array read
  input  logic          i_comp_bank,
  input  logic          i_rd_en,
  input  logic [4:0]    i_rd_k,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [4:0]    i_rd_col,     // j0 multiple of 8: [2:0] unused (AS-04)
  /* verilator lint_on UNUSEDSIGNAL */
  output logic [63:0]   o_rd_data
);

localparam int NB  = 2;
localparam int NS  = 2;               // Q = P/4 sub-banks per bank
localparam int AW  = 7;               // 128 words per sub-bank

logic [AW-1:0] dma_addr;
logic [AW-1:0] cmp_addr;
logic [31:0]   rdata [NB][NS];

logic          bank_q;                // output select, loaded every cycle

// -----------------------------------------------------------------------------
// B1: local addresses
// -----------------------------------------------------------------------------
assign dma_addr = i_dw_addr[7:1];
assign cmp_addr = {i_rd_k, i_rd_col[4:3]};

// -----------------------------------------------------------------------------
// B2: sub-bank RAMs with DMA / compute port mux
// -----------------------------------------------------------------------------
for (genvar b = 0; b < NB; b++) begin : g_bank
  for (genvar s = 0; s < NS; s++) begin : g_sub
    logic dma_sel;
    logic cmp_sel;

    assign dma_sel = i_dw_valid && (i_dw_bank == 1'(b)) && (i_dw_addr[0] == 1'(s));
    assign cmp_sel = i_rd_en && (i_comp_bank == 1'(b));

    gemm_spm_ram #(.DEPTH(128), .BE(1'b0)) u_ram (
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
// B3: output select register + bank mux (lanes 0..3 sub-bank 0, 4..7 sub-bank 1)
// -----------------------------------------------------------------------------
always_ff @(posedge clk) begin
  bank_q <= i_comp_bank;
end

assign o_rd_data = {rdata[bank_q][1], rdata[bank_q][0]};

endmodule
