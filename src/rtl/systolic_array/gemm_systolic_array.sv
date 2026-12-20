// =============================================================================
// gemm_systolic_array.sv — 8x8 output-stationary systolic array (top)
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf
// Submodules: gemm_tile_seq, gemm_skew, gemm_pe_grid (gemm_pe), gemm_drain
// =============================================================================
module gemm_systolic_array #(
  parameter int P = 8,
  parameter int L_VPU = 4
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              i_soft_clr,
  // ---- control (FSM)
  input  logic              i_pe_start,
  output logic              o_pe_done,
  output logic              o_busy,
  input  logic [31:0]       i_matrix_dim,     // [7:0] M, [15:8] N, [23:16] K
  // ---- read A, B (SRAM, latency 1)
  output logic              o_a_rd_en,
  output logic [4:0]        o_a_rd_row,
  output logic [4:0]        o_a_rd_k,
  input  logic [8*P-1:0]    i_a_rd_data,
  output logic              o_b_rd_en,
  output logic [4:0]        o_b_rd_k,
  output logic [4:0]        o_b_rd_col,
  input  logic [8*P-1:0]    i_b_rd_data,
  // ---- result row stream (VPU)
  output logic              o_row_valid,
  output logic [4:0]        o_row_idx,
  output logic [4:0]        o_row_col,
  output logic [32*P-1:0]   o_row_data,
  output logic [P-1:0]      o_row_mask
);

// elaboration checks: submodules are written for P = 8 only,
// L_VPU must match the VPU latency in gemm_pkg
if (P != 8) begin : g_p_check
  $error("gemm_systolic_array: only P = 8 is supported");
end
if (L_VPU != gemm_pkg::VPU_LATENCY) begin : g_lvpu_check
  $error("gemm_systolic_array: L_VPU must equal gemm_pkg::VPU_LATENCY");
end

// control
logic         start_acc;      // start accepted (array idle)
logic         final_row;      // last row segment of the task (from drain)
logic  [L_VPU:0] done_dly;    // final -> done delay line (L_VPU + 1 regs)

// tile_seq -> SRAM / skew / drain
logic         rd_en;
logic  [4:0]  rd_i0;
logic  [4:0]  rd_j0;
logic  [4:0]  rd_k;
logic  [7:0]  row_vld;
logic         first;
logic         last;
logic         meta_push;
logic  [4:0]  meta_i0;
logic  [4:0]  meta_j0;
logic  [7:0]  meta_mask;
logic  [3:0]  meta_rows;
logic         meta_last_tile;

// skew -> grid
logic  [63:0] west_a;
logic  [7:0]  west_vld;
logic  [7:0]  west_first;
logic  [7:0]  west_last;
logic  [63:0] north_b;

// grid -> drain
logic  [2047:0] res_bus;
logic  [7:0]  east_vld;
logic  [7:0]  east_last;

// DIM[31:24] is always 0 (checked by FSM), not used
/* verilator lint_off UNUSEDSIGNAL */
logic         unused_dim;
/* verilator lint_on UNUSEDSIGNAL */
assign unused_dim = ^i_matrix_dim[31:24];

// -----------------------------------------------------------------------------
// B1: start accept (start while busy is ignored)
// -----------------------------------------------------------------------------
assign start_acc = i_pe_start & ~o_busy;

// -----------------------------------------------------------------------------
// B2: tile sequencer
// -----------------------------------------------------------------------------
gemm_tile_seq u_seq (
  .clk              (clk),
  .rst_n            (rst_n),
  .i_clr            (i_soft_clr),
  .i_start          (start_acc),
  .i_matrix_dim     (i_matrix_dim[23:0]),
  .o_rd_en          (rd_en),
  .o_rd_i0          (rd_i0),
  .o_rd_j0          (rd_j0),
  .o_rd_k           (rd_k),
  .o_row_vld        (row_vld),
  .o_first          (first),
  .o_last           (last),
  .o_meta_push      (meta_push),
  .o_meta_i0        (meta_i0),
  .o_meta_j0        (meta_j0),
  .o_meta_mask      (meta_mask),
  .o_meta_rows      (meta_rows),
  .o_meta_last_tile (meta_last_tile)
);

// SRAM read ports: A and B share enable and k
assign o_a_rd_en  = rd_en;
assign o_a_rd_row = rd_i0;
assign o_a_rd_k   = rd_k;
assign o_b_rd_en  = rd_en;
assign o_b_rd_k   = rd_k;
assign o_b_rd_col = rd_j0;

// -----------------------------------------------------------------------------
// B3: skew
// -----------------------------------------------------------------------------
gemm_skew u_skew (
  .clk          (clk),
  .rst_n        (rst_n),
  .i_clr        (i_soft_clr),
  .i_rd_en      (rd_en),
  .i_row_vld    (row_vld),
  .i_first      (first),
  .i_last       (last),
  .i_a_data     (i_a_rd_data),
  .i_b_data     (i_b_rd_data),
  .o_west_a     (west_a),
  .o_west_vld   (west_vld),
  .o_west_first (west_first),
  .o_west_last  (west_last),
  .o_north_b    (north_b)
);

// -----------------------------------------------------------------------------
// B4: PE grid
// -----------------------------------------------------------------------------
gemm_pe_grid u_grid (
  .clk          (clk),
  .rst_n        (rst_n),
  .i_clr        (i_soft_clr),
  .i_west_a     (west_a),
  .i_west_vld   (west_vld),
  .i_west_first (west_first),
  .i_west_last  (west_last),
  .i_north_b    (north_b),
  .o_res_bus    (res_bus),
  .o_east_vld   (east_vld),
  .o_east_last  (east_last)
);

// -----------------------------------------------------------------------------
// B5: drain
// -----------------------------------------------------------------------------
gemm_drain u_drain (
  .clk              (clk),
  .rst_n            (rst_n),
  .i_clr            (i_soft_clr),
  .i_res_bus        (res_bus),
  .i_east_vld       (east_vld),
  .i_east_last      (east_last),
  .i_meta_push      (meta_push),
  .i_meta_i0        (meta_i0),
  .i_meta_j0        (meta_j0),
  .i_meta_mask      (meta_mask),
  .i_meta_rows      (meta_rows),
  .i_meta_last_tile (meta_last_tile),
  .o_row_valid      (o_row_valid),
  .o_row_idx        (o_row_idx),
  .o_row_col        (o_row_col),
  .o_row_data       (o_row_data),
  .o_row_mask       (o_row_mask),
  .o_final          (final_row)
);

// -----------------------------------------------------------------------------
// B6: o_pe_done = final delayed L_VPU + 1 cycles (reset/clear to 0)
// -----------------------------------------------------------------------------
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    done_dly <= '0;
  end else if (i_soft_clr) begin
    done_dly <= '0;
  end else begin
    done_dly <= {done_dly[L_VPU-1:0], final_row};
  end
end

assign o_pe_done = done_dly[L_VPU];

// -----------------------------------------------------------------------------
// B7: o_busy, set on accepted start, cleared on done
// -----------------------------------------------------------------------------
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    o_busy <= 1'b0;
  end else if (i_soft_clr) begin
    o_busy <= 1'b0;
  end else if (start_acc) begin
    o_busy <= 1'b1;
  end else if (o_pe_done) begin
    o_busy <= 1'b0;
  end
end

// -----------------------------------------------------------------------------
// B8: assertions (simulation only)
// -----------------------------------------------------------------------------
`ifndef SYNTHESIS
// AS-01: no start while busy
as01_start_idle: assert property (@(posedge clk) disable iff (!rst_n || i_soft_clr)
  i_pe_start |-> !o_busy);
// AS-02: A and B read together
as02_rd_en_eq: assert property (@(posedge clk) disable iff (!rst_n)
  o_a_rd_en == o_b_rd_en);
// AS-05: dim stable while busy
as05_dim_stable: assert property (@(posedge clk) disable iff (!rst_n || i_soft_clr)
  o_busy |-> $stable(i_matrix_dim));
// AS-06: row segment inside the task (M = dim[7:0], N = dim[15:8])
as06_row_range: assert property (@(posedge clk) disable iff (!rst_n || i_soft_clr)
  o_row_valid |-> ({3'b0, o_row_idx} < i_matrix_dim[7:0]) && ({3'b0, o_row_col} < i_matrix_dim[15:8]));
// AS-09: DIM[31:24] is 0 on start
as09_dim_top: assert property (@(posedge clk) disable iff (!rst_n || i_soft_clr)
  i_pe_start |-> (i_matrix_dim[31:24] == 8'd0));
`endif

endmodule
