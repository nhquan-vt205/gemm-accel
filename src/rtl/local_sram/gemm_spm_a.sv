// =============================================================================
// gemm_spm_a.sv — scratchpad buffer A (2 banks x 8 sub-banks, 32 x 32 bit each)
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf, tables 5-1, 5-3, 6-3
//
// Logical word a = {i[4:0], kw[2:0]}: sub-bank i[2:0] = a[5:3], local {a[7:6], a[2:0]}.
// Vector read (i0, k): sub-bank r reads {i0[4:3], k[4:2]}, lane r = byte k[1:0].
// Port mux per sub-bank (D-12): en = dma_sel | cmp_sel, DMA wins.
// =============================================================================
module gemm_spm_a (
  input  logic          clk,
  // ---- DMA write (buffer A already decoded)
  input  logic          i_dw_valid,
  input  logic          i_dw_bank,
  input  logic [7:0]    i_dw_addr,
  input  logic [31:0]   i_dw_data,
  // ---- array read
  input  logic          i_comp_bank,
  input  logic          i_rd_en,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [4:0]    i_rd_row,     // i0 multiple of 8: [2:0] unused (AS-04)
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [4:0]    i_rd_k,
  output logic [63:0]   o_rd_data
);

localparam int NB  = 2;
localparam int NS  = 8;               // sub-banks per bank
localparam int AW  = 5;               // 32 words per sub-bank

logic [AW-1:0] dma_addr;              // local address of the DMA word
logic [AW-1:0] cmp_addr;              // local address of the vector read
logic [31:0]   rdata [NB][NS];        // RAM output registers

// output select, loaded every cycle (D-21: data registers, no reset)
logic          bank_q;
logic [1:0]    byte_q;

// -----------------------------------------------------------------------------
// B1: local addresses
// -----------------------------------------------------------------------------
assign dma_addr = {i_dw_addr[7:6], i_dw_addr[2:0]};
assign cmp_addr = {i_rd_row[4:3], i_rd_k[4:2]};

// -----------------------------------------------------------------------------
// B2: sub-bank RAMs with DMA / compute port mux
// -----------------------------------------------------------------------------
for (genvar b = 0; b < NB; b++) begin : g_bank
  for (genvar s = 0; s < NS; s++) begin : g_sub
    logic dma_sel;
    logic cmp_sel;

    assign dma_sel = i_dw_valid && (i_dw_bank == 1'(b)) && (i_dw_addr[5:3] == 3'(s));
    assign cmp_sel = i_rd_en && (i_comp_bank == 1'(b));

    gemm_spm_ram #(.DEPTH(32), .BE(1'b0)) u_ram (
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
// B3: output select registers + bank / byte mux
// -----------------------------------------------------------------------------
always_ff @(posedge clk) begin
  bank_q <= i_comp_bank;
  byte_q <= i_rd_k[1:0];
end

always_comb begin
  for (int r = 0; r < NS; r++) begin
    o_rd_data[8*r +: 8] = rdata[bank_q][r][8*byte_q +: 8];
  end
end

endmodule
