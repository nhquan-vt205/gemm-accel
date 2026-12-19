// =============================================================================
// gemm_skew.sv — skew (alignment + diagonal delay) of the systolic array inputs
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf, section 5.3 (gemm_skew)
// =============================================================================
module gemm_skew (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_clr,
  // ---- flags from tile_seq (same cycle as SRAM read request)
  input  logic        i_rd_en,
  input  logic [7:0]  i_row_vld,
  input  logic        i_first,
  input  logic        i_last,
  // ---- data from SRAM (1 cycle after read request)
  input  logic [63:0] i_a_data,
  input  logic [63:0] i_b_data,
  // ---- output to west edge of PE grid (row r)
  output logic [63:0] o_west_a,
  output logic [7:0]  o_west_vld,
  output logic [7:0]  o_west_first,
  output logic [7:0]  o_west_last,
  // ---- output to north edge of PE grid (column c)
  output logic [63:0] o_north_b
);

// alignment stage (flags of each row, 1 cycle after read request)
logic  [7:0]  vld_al;
logic  [7:0]  first_al;
logic  [7:0]  last_al;

// -----------------------------------------------------------------------------
// B1: alignment stage, match flags with SRAM read latency (8 x 3 = 24 bit)
// -----------------------------------------------------------------------------
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    vld_al   <= '0;
    first_al <= '0;
    last_al  <= '0;
  end else if (i_clr) begin
    vld_al   <= '0;
    first_al <= '0;
    last_al  <= '0;
  end else begin
    vld_al   <= {8{i_rd_en}} & i_row_vld;
    first_al <= {8{i_first}};
    last_al  <= {8{i_last}};
  end
end

// -----------------------------------------------------------------------------
// B2: A lane r + flags of row r through r registers (row 0: no register)
// -----------------------------------------------------------------------------
for (genvar r = 0; r < 8; r++) begin : g_row
  if (r == 0) begin : g_pass
    assign o_west_a[7:0]   = i_a_data[7:0];
    assign o_west_vld[0]   = vld_al[0];
    assign o_west_first[0] = first_al[0];
    assign o_west_last[0]  = last_al[0];
  end else begin : g_dly
    logic [7:0] a_q     [r];        // stage s = delay s + 1
    logic       vld_q   [r];
    logic       first_q [r];
    logic       last_q  [r];

    // data regs, no reset
    always_ff @(posedge clk) begin
      a_q[0] <= i_a_data[8*r +: 8];
      for (int s = 1; s < r; s++) begin
        a_q[s] <= a_q[s-1];
      end
    end

    // flag regs, reset/clear to 0
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        for (int s = 0; s < r; s++) begin
          vld_q[s]   <= 1'b0;
          first_q[s] <= 1'b0;
          last_q[s]  <= 1'b0;
        end
      end else if (i_clr) begin
        for (int s = 0; s < r; s++) begin
          vld_q[s]   <= 1'b0;
          first_q[s] <= 1'b0;
          last_q[s]  <= 1'b0;
        end
      end else begin
        vld_q[0]   <= vld_al[r];
        first_q[0] <= first_al[r];
        last_q[0]  <= last_al[r];
        for (int s = 1; s < r; s++) begin
          vld_q[s]   <= vld_q[s-1];
          first_q[s] <= first_q[s-1];
          last_q[s]  <= last_q[s-1];
        end
      end
    end

    assign o_west_a[8*r +: 8] = a_q[r-1];
    assign o_west_vld[r]      = vld_q[r-1];
    assign o_west_first[r]    = first_q[r-1];
    assign o_west_last[r]     = last_q[r-1];
  end
end

// -----------------------------------------------------------------------------
// B3: B lane c through c registers (column 0: no register)
// -----------------------------------------------------------------------------
for (genvar c = 0; c < 8; c++) begin : g_col
  if (c == 0) begin : g_pass
    assign o_north_b[7:0] = i_b_data[7:0];
  end else begin : g_dly
    logic [7:0] b_q [c];            // stage s = delay s + 1

    // data regs, no reset
    always_ff @(posedge clk) begin
      b_q[0] <= i_b_data[8*c +: 8];
      for (int s = 1; s < c; s++) begin
        b_q[s] <= b_q[s-1];
      end
    end

    assign o_north_b[8*c +: 8] = b_q[c-1];
  end
end

endmodule
