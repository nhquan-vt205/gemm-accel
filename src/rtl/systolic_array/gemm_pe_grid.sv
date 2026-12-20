// =============================================================================
// gemm_pe_grid.sv — 8x8 grid of gemm_pe (A flows east, B flows south)
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf, section 5.4 (gemm_pe_grid)
// =============================================================================
module gemm_pe_grid (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          i_clr,
  // ---- west edge from skew (row r)
  input  logic [63:0]   i_west_a,
  input  logic [7:0]    i_west_vld,
  input  logic [7:0]    i_west_first,
  input  logic [7:0]    i_west_last,
  // ---- north edge from skew (column c)
  input  logic [63:0]   i_north_b,
  // ---- output to drain
  output logic [2047:0] o_res_bus,
  output logic [7:0]    o_east_vld,
  output logic [7:0]    o_east_last
);

// horizontal links: [r][c] = input of PE(r, c), [r][8] = east output of row r
// vertical links  : [r][c] = input of PE(r, c), [8][c] = south output of column c
// (o_a / o_first of column 7 and o_b of row 7 are unused)
/* verilator lint_off UNUSEDSIGNAL */
logic  [7:0]  a_h     [8][9];
logic         vld_h   [8][9];
logic         first_h [8][9];
logic         last_h  [8][9];
logic  [7:0]  b_v     [9][8];
/* verilator lint_on UNUSEDSIGNAL */

// -----------------------------------------------------------------------------
// B1: edge inputs (west: A + flags, north: B)
// -----------------------------------------------------------------------------
for (genvar r = 0; r < 8; r++) begin : g_west
  assign a_h[r][0]     = i_west_a[8*r +: 8];
  assign vld_h[r][0]   = i_west_vld[r];
  assign first_h[r][0] = i_west_first[r];
  assign last_h[r][0]  = i_west_last[r];
end

for (genvar c = 0; c < 8; c++) begin : g_north
  assign b_v[0][c] = i_north_b[8*c +: 8];
end

// -----------------------------------------------------------------------------
// B2: PE array, PE(r, c) at res_bus[(r*8 + c)*32 +: 32]
// -----------------------------------------------------------------------------
for (genvar r = 0; r < 8; r++) begin : g_r
  for (genvar c = 0; c < 8; c++) begin : g_c
    gemm_pe u_pe (
      .clk     (clk),
      .rst_n   (rst_n),
      .i_clr   (i_clr),
      .i_a     (a_h[r][c]),
      .i_vld   (vld_h[r][c]),
      .i_first (first_h[r][c]),
      .i_last  (last_h[r][c]),
      .i_b     (b_v[r][c]),
      .o_a     (a_h[r][c+1]),
      .o_vld   (vld_h[r][c+1]),
      .o_first (first_h[r][c+1]),
      .o_last  (last_h[r][c+1]),
      .o_b     (b_v[r+1][c]),
      .o_res   (o_res_bus[(r*8 + c)*32 +: 32])
    );
  end
end

// -----------------------------------------------------------------------------
// B3: east flags of PE(r, 7) to drain
// -----------------------------------------------------------------------------
for (genvar r = 0; r < 8; r++) begin : g_east
  assign o_east_vld[r]  = vld_h[r][8];
  assign o_east_last[r] = last_h[r][8];
end

endmodule
