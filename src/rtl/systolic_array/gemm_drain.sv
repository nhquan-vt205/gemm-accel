// =============================================================================
// gemm_drain.sv — drain of the systolic array (row results to VPU)
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf, section 5.5 (gemm_drain)
// =============================================================================
module gemm_drain (
  input  logic          clk,
  input  logic          rst_n,
  input  logic          i_clr,
  // ---- results and east flags from PE grid
  input  logic [2047:0] i_res_bus,
  input  logic [7:0]    i_east_vld,
  input  logic [7:0]    i_east_last,
  // ---- tile metadata from tile_seq
  input  logic          i_meta_push,
  input  logic [4:0]    i_meta_i0,
  input  logic [4:0]    i_meta_j0,
  input  logic [7:0]    i_meta_mask,
  input  logic [3:0]    i_meta_rows,
  input  logic          i_meta_last_tile,
  // ---- row segment to VPU
  output logic          o_row_valid,
  output logic [4:0]    o_row_idx,
  output logic [4:0]    o_row_col,
  output logic [255:0]  o_row_data,
  output logic [7:0]    o_row_mask,
  output logic          o_final
);

// metadata entry: {i0, j0, mask, rows, last_tile} = 5 + 5 + 8 + 4 + 1 = 23 bit
typedef struct packed {
  logic [4:0] i0;
  logic [4:0] j0;
  logic [7:0] mask;
  logic [3:0] rows;
  logic       last_tile;
} meta_t;

// row trigger (one-hot or zero)
logic  [7:0]   trig;
logic          any_trig;
logic  [2:0]   trig_idx;

// metadata FIFO (2 entries)
meta_t         fifo_mem [2];
logic          wr_ptr;
logic          rd_ptr;
logic  [1:0]   cnt;
logic          push;
logic          pop;
meta_t         push_ent;

// tile being drained (entry popped at last trig[0])
meta_t         cur;
meta_t         sel;          // metadata used this cycle

// row select
logic  [255:0] row_res;

// -----------------------------------------------------------------------------
// B1: row trigger + one-hot encode
// -----------------------------------------------------------------------------
assign trig     = i_east_vld & i_east_last;
assign any_trig = |trig;

always_comb begin
  trig_idx = '0;
  for (int r = 0; r < 8; r++) begin
    if (trig[r]) begin
      trig_idx = trig_idx | 3'(r);    // OR-encode, valid for one-hot
    end
  end
end

// -----------------------------------------------------------------------------
// B2: metadata FIFO, push on i_meta_push, pop on trig[0]
// -----------------------------------------------------------------------------
assign push     = i_meta_push;
assign pop      = trig[0];
assign push_ent = '{i0: i_meta_i0, j0: i_meta_j0, mask: i_meta_mask,
                    rows: i_meta_rows, last_tile: i_meta_last_tile};

always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    wr_ptr      <= 1'b0;
    rd_ptr      <= 1'b0;
    cnt         <= '0;
    fifo_mem[0] <= '0;
    fifo_mem[1] <= '0;
  end else if (i_clr) begin
    wr_ptr      <= 1'b0;
    rd_ptr      <= 1'b0;
    cnt         <= '0;
    fifo_mem[0] <= '0;
    fifo_mem[1] <= '0;
  end else begin
    if (push) begin
      fifo_mem[wr_ptr] <= push_ent;
      wr_ptr           <= ~wr_ptr;
    end
    if (pop) begin
      rd_ptr <= ~rd_ptr;
    end
    cnt <= cnt + {1'b0, push} - {1'b0, pop};
  end
end

// -----------------------------------------------------------------------------
// B3: current tile register, loaded with FIFO head on trig[0]
// -----------------------------------------------------------------------------
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    cur <= '0;
  end else if (i_clr) begin
    cur <= '0;
  end else if (pop) begin
    cur <= fifo_mem[rd_ptr];
  end
end

// row 0 uses the entry popped this cycle, rows 1..7 the held one
assign sel = trig[0] ? fifo_mem[rd_ptr] : cur;

// -----------------------------------------------------------------------------
// B4: 8:1 one-hot mux on res rows (8 x 32 bit per row)
// -----------------------------------------------------------------------------
always_comb begin
  row_res = '0;
  for (int r = 0; r < 8; r++) begin
    row_res = row_res | ({256{trig[r]}} & i_res_bus[256*r +: 256]);
  end
end

// -----------------------------------------------------------------------------
// B5: output registers
// -----------------------------------------------------------------------------
// flags, reset/clear to 0
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    o_row_valid <= 1'b0;
    o_final     <= 1'b0;
  end else if (i_clr) begin
    o_row_valid <= 1'b0;
    o_final     <= 1'b0;
  end else begin
    o_row_valid <= any_trig;
    o_final     <= any_trig & sel.last_tile & ({1'b0, trig_idx} == sel.rows - 4'd1);
  end
end

// row fields, reset to 0 (no clear, gated by o_row_valid)
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    o_row_idx  <= '0;
    o_row_col  <= '0;
    o_row_mask <= '0;
  end else if (any_trig) begin
    o_row_idx  <= sel.i0 + {2'b0, trig_idx};
    o_row_col  <= sel.j0;
    o_row_mask <= sel.mask;
  end
end

// row data, no reset
always_ff @(posedge clk) begin
  if (any_trig) begin
    o_row_data <= row_res;
  end
end

// -----------------------------------------------------------------------------
// B6: assertions (simulation only)
// -----------------------------------------------------------------------------
`ifndef SYNTHESIS
// AS-03: at most one row triggers per cycle
as03_trig_onehot0: assert property (@(posedge clk) disable iff (!rst_n || i_clr)
  $onehot0(trig));
// AS-04: no push when full, no pop when empty
as04_fifo_ovf: assert property (@(posedge clk) disable iff (!rst_n || i_clr)
  !(push && !pop && cnt == 2'd2));
as04_fifo_udf: assert property (@(posedge clk) disable iff (!rst_n || i_clr)
  !(pop && cnt == 2'd0));
`endif

endmodule
