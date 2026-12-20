// =============================================================================
// gemm_spm_c.sv — scratchpad buffer C (2 banks x 8 sub-banks, 128 x 32 bit, byte enable)
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf, tables 5-1, 5-3, 6-6
//
// Logical word a[9:0]: sub-bank a[2:0], local a[9:3].
// Row write (i, j0), fmt = 0 (INT32): lane c -> sub-bank c, local {i, j0[4:3]},
//   data[32c +: 32], 4 byte enables = mask[c].
// Row write, fmt = 1 (INT8): word w (0, 1) = {i, j0/4 + w} -> sub-bank {j0[4:3], w},
//   local i; data[32w +: 32], byte enable e = mask[4w + e]. Other sub-banks untouched.
// DMA word read: sub-bank a[2:0], local a[9:3]; bank and sub-bank are registered
// to select the output one cycle later.
// Port mux per sub-bank (D-12): en = dma_sel | cmp_sel, DMA wins.
// =============================================================================
module gemm_spm_c (
  input  logic          clk,
  // ---- DMA read
  input  logic          i_dr_valid,
  input  logic          i_dr_bank,
  input  logic [9:0]    i_dr_addr,
  output logic [31:0]   o_dr_rdata,
  // ---- VPU write
  input  logic          i_comp_bank,
  input  logic          i_wr_en,
  input  logic          i_wr_fmt,
  input  logic [4:0]    i_wr_row,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [4:0]    i_wr_col,     // j0 multiple of 8: [2:0] unused (AS-04)
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [255:0]  i_wr_data,
  input  logic [7:0]    i_wr_mask
);

localparam int NB  = 2;
localparam int NS  = 8;
localparam int AW  = 7;               // 128 words per sub-bank

logic [AW-1:0] dma_addr;
logic [AW-1:0] cmp_addr32;            // INT32 local address {i, j0[4:3]}
logic [AW-1:0] cmp_addr8;             // INT8 local address i

// per sub-bank write lane (shared by both banks)
logic [31:0]   cmp_wdata [NS];
logic [3:0]    cmp_be    [NS];
logic [AW-1:0] cmp_addr  [NS];

logic [31:0]   rdata [NB][NS];

// output select, loaded every cycle
logic          bank_q;
logic [2:0]    sub_q;

// -----------------------------------------------------------------------------
// B1: local addresses
// -----------------------------------------------------------------------------
assign dma_addr   = i_dr_addr[9:3];
assign cmp_addr32 = {i_wr_row, i_wr_col[4:3]};
assign cmp_addr8  = {2'b00, i_wr_row};

// -----------------------------------------------------------------------------
// B2: row write -> per sub-bank word, byte enable and address
// -----------------------------------------------------------------------------
always_comb begin
  for (int s = 0; s < NS; s++) begin
    if (!i_wr_fmt) begin
      // INT32: lane s, whole word
      cmp_wdata[s] = i_wr_data[32*s +: 32];
      cmp_be[s]    = {4{i_wr_mask[s]}};
      cmp_addr[s]  = cmp_addr32;
    end else begin
      // INT8: sub-bank {j0[4:3], w} takes packed word w = s[0]
      cmp_wdata[s] = i_wr_data[32*(s % 2) +: 32];
      cmp_be[s]    = (2'(s / 2) == i_wr_col[4:3]) ? i_wr_mask[4*(s % 2) +: 4] : 4'h0;
      cmp_addr[s]  = cmp_addr8;
    end
  end
end

// -----------------------------------------------------------------------------
// B3: sub-bank RAMs with DMA / compute port mux
// -----------------------------------------------------------------------------
for (genvar b = 0; b < NB; b++) begin : g_bank
  for (genvar s = 0; s < NS; s++) begin : g_sub
    logic dma_sel;
    logic cmp_sel;

    assign dma_sel = i_dr_valid && (i_dr_bank == 1'(b)) && (i_dr_addr[2:0] == 3'(s));
    assign cmp_sel = i_wr_en && (i_comp_bank == 1'(b)) && (|cmp_be[s]);

    gemm_spm_ram #(.DEPTH(128), .BE(1'b1)) u_ram (
      .clk     (clk),
      .i_en    (dma_sel || cmp_sel),
      .i_we    (!dma_sel),
      .i_be    (cmp_be[s]),
      .i_addr  (dma_sel ? dma_addr : cmp_addr[s]),
      .i_wdata (cmp_wdata[s]),
      .o_rdata (rdata[b][s])
    );
  end
end

// -----------------------------------------------------------------------------
// B4: output select registers + bank / sub-bank mux
// -----------------------------------------------------------------------------
always_ff @(posedge clk) begin
  bank_q <= i_dr_bank;
  sub_q  <= i_dr_addr[2:0];
end

assign o_dr_rdata = rdata[bank_q][sub_q];

endmodule
