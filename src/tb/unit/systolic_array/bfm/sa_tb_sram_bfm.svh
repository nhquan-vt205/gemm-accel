// =============================================================================
// bfm/sa_tb_sram_bfm.svh — A/B SRAM read BFM
// Included inside module tb_gemm_systolic_array
//
// Data returns exactly 1 cycle after the request (spec par 3-2). A lane outside the
// matrix (row >= M, column >= N) or a cycle without request returns X, so any use of
// a lane the RTL must ignore shows up as X on Questa.
// =============================================================================

  always_ff @(posedge clk) begin
    for (int l = 0; l < P; l++) begin
      i_a_rd_data[8*l +: 8] <= (o_a_rd_en && (int'(o_a_rd_row) + l) < M && int'(o_a_rd_k) < K)
                               ? a_mem[o_a_rd_row + l][8*o_a_rd_k +: 8] : 8'hxx;
      i_b_rd_data[8*l +: 8] <= (o_b_rd_en && (int'(o_b_rd_col) + l) < N && int'(o_b_rd_k) < K)
                               ? b_mem[o_b_rd_k][8*(o_b_rd_col + l) +: 8] : 8'hxx;
    end
  end
