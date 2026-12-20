// =============================================================================
// gemm_tile_seq.sv — tile sequencer of the systolic array
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf, section 5.2 (gemm_tile_seq)
// =============================================================================
module gemm_tile_seq (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_clr,
  // ---- control
  input  logic        i_start,
  input  logic [23:0] i_matrix_dim,     // [7:0] M, [15:8] N, [23:16] K
  // ---- read request to SRAM (A and B)
  output logic        o_rd_en,
  output logic [4:0]  o_rd_i0,
  output logic [4:0]  o_rd_j0,
  output logic [4:0]  o_rd_k,
  // ---- flags to skew
  output logic [7:0]  o_row_vld,
  output logic        o_first,
  output logic        o_last,
  // ---- tile metadata to drain
  output logic        o_meta_push,
  output logic [4:0]  o_meta_i0,
  output logic [4:0]  o_meta_j0,
  output logic [7:0]  o_meta_mask,
  output logic [3:0]  o_meta_rows,
  output logic        o_meta_last_tile
);

localparam logic TILE_SEQ_IDLE  = 1'b0;
localparam logic TILE_SEQ_ISSUE = 1'b1;

// config registers (M, N, K up to 32 -> 6 bits)
logic  [5:0]  m;
logic  [5:0]  n;
logic  [5:0]  k;

// derived limits (only some bits of m_m1/n_m1/k_m1 are used)
/* verilator lint_off UNUSEDSIGNAL */
logic  [5:0]  m_m1;
logic  [5:0]  n_m1;
logic  [5:0]  k_m1;
logic         unused_dim;     // M, N, K <= 32: top bits of each field unused
/* verilator lint_on UNUSEDSIGNAL */
logic  [1:0]  tm_last;        // TM - 1
logic  [1:0]  tn_last;        // TN - 1
logic  [4:0]  k_last;         // K - 1
logic  [4:0]  slot_last;      // max(K, 8) - 1

// fsm
logic         state;
logic         next_state;
logic         start_acc;      // start accepted in IDLE
logic         issue;

// counters
logic  [4:0]  cnt;            // slot in tile
logic  [1:0]  tj;             // tile column (inner loop)
logic  [1:0]  ti;             // tile row (outer loop)
logic  [4:0]  next_cnt;
logic  [1:0]  next_tj;
logic  [1:0]  next_ti;
logic         slot_end;       // last slot of tile
logic         tj_end;         // last tile column
logic         ti_end;         // last tile row
logic         tile_done;      // last slot of last tile
logic  [4:0]  i0;
logic  [4:0]  j0;

// outputs
logic         rd_en;
logic         last;
logic  [5:0]  rows_rem;       // M - i0

// -----------------------------------------------------------------------------
// B1: latch config on start (data reg, no reset)
// -----------------------------------------------------------------------------
always_ff @(posedge clk) begin
  if (start_acc) begin
    m <= i_matrix_dim[5:0];
    n <= i_matrix_dim[13:8];
    k <= i_matrix_dim[21:16];
  end
end

// -----------------------------------------------------------------------------
// B2: derived limits
// -----------------------------------------------------------------------------
assign unused_dim = ^{i_matrix_dim[23:22], i_matrix_dim[15:14], i_matrix_dim[7:6]};

always_comb begin
  m_m1      = m - 6'd1;
  n_m1      = n - 6'd1;
  k_m1      = k - 6'd1;
  tm_last   = m_m1[4:3];
  tn_last   = n_m1[4:3];
  k_last    = k_m1[4:0];
  slot_last = (k_last < 5'd7) ? 5'd7 : k_last;
end

// -----------------------------------------------------------------------------
// B3: fsm IDLE <-> ISSUE
// -----------------------------------------------------------------------------
assign start_acc = i_start & (state == TILE_SEQ_IDLE);
assign issue     = (state == TILE_SEQ_ISSUE);

always_comb begin
  case (state)
    TILE_SEQ_IDLE  : next_state = start_acc ? TILE_SEQ_ISSUE : TILE_SEQ_IDLE;
    TILE_SEQ_ISSUE : next_state = tile_done ? TILE_SEQ_IDLE  : TILE_SEQ_ISSUE;
    default        : next_state = TILE_SEQ_IDLE;
  endcase
end

always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    state <= TILE_SEQ_IDLE;
  end else if (i_clr) begin
    state <= TILE_SEQ_IDLE;
  end else begin
    state <= next_state;
  end
end

// -----------------------------------------------------------------------------
// B4: counters, one slot per cycle (cnt inner, tj middle, ti outer)
// -----------------------------------------------------------------------------
assign slot_end  = (cnt == slot_last);
assign tj_end    = (tj  == tn_last);
assign ti_end    = (ti  == tm_last);
assign tile_done = issue & slot_end & tj_end & ti_end;

always_comb begin
  if (!issue || tile_done) begin      // idle or finished: clear
    next_cnt = '0;
    next_tj  = '0;
    next_ti  = '0;
  end else if (slot_end) begin        // next tile
    next_cnt = '0;
    next_tj  = tj_end ? 2'd0 : (tj + 2'd1);
    next_ti  = tj_end ? (ti + 2'd1) : ti;
  end else begin                      // next slot
    next_cnt = cnt + 5'd1;
    next_tj  = tj;
    next_ti  = ti;
  end
end

always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    cnt <= '0;
    tj  <= '0;
    ti  <= '0;
  end else if (i_clr) begin
    cnt <= '0;
    tj  <= '0;
    ti  <= '0;
  end else begin
    cnt <= next_cnt;
    tj  <= next_tj;
    ti  <= next_ti;
  end
end

assign i0 = {ti, 3'b000};             // 8 * ti
assign j0 = {tj, 3'b000};             // 8 * tj

// -----------------------------------------------------------------------------
// B5: read request (slots cnt >= K are bubbles)
// -----------------------------------------------------------------------------
assign rd_en = issue & (cnt <= k_last);

assign o_rd_en = rd_en;
assign o_rd_i0 = i0;
assign o_rd_j0 = j0;
assign o_rd_k  = cnt;

// -----------------------------------------------------------------------------
// B6: flags to skew
// -----------------------------------------------------------------------------
assign last = (cnt == k_last);

always_comb begin
  for (int r = 0; r < 8; r++) begin
    o_row_vld[r] = issue & (({1'b0, i0} + 6'(r)) < m);   // i0 + r < M
  end
end

assign o_first = (cnt == 5'd0);
assign o_last  = last;

// -----------------------------------------------------------------------------
// B7: tile metadata, pushed with the last read of the tile
// -----------------------------------------------------------------------------
assign rows_rem = m - {1'b0, i0};

always_comb begin
  for (int c = 0; c < 8; c++) begin
    o_meta_mask[c] = ({1'b0, j0} + 6'(c)) < n;           // j0 + c < N
  end
end

assign o_meta_push      = rd_en & last;
assign o_meta_i0        = i0;
assign o_meta_j0        = j0;
assign o_meta_rows      = (rows_rem >= 6'd8) ? 4'd8 : rows_rem[3:0];   // min(8, M - i0)
assign o_meta_last_tile = tj_end & ti_end;

endmodule
