// Đếm từ cạnh nhận start đến cạnh trả done/error. Busy bao gồm cạnh cuối.
// FETCH trả w15 cùng done. Độ trễ đầu lệnh thay đổi theo simulation seed.
int rd_left, wr_left, pe_left, fetch_idx, store_idx;
logic rd_bad, wr_bad, fetching;
logic [31:0] delay_rng;
`ifdef FSM_DMA
  `include "dma_link.svh"
`else
assign rd_busy = rd_left != 0;
assign wr_busy = wr_left != 0;
assign rd_done = rd_left == 1 && !rd_bad;
assign rd_error = rd_left == 1 && rd_bad;
assign wr_done = wr_left == 1 && !wr_bad;
assign wr_error = wr_left == 1 && wr_bad;
assign desc_valid = fetching && rd_busy && rd_left <= 16 && !rd_abort;
assign desc_idx = 4'(16 - rd_left);
assign desc_data = desc_valid ? d[fetch_idx][desc_idx] : 0;

always @(posedge clk) begin
  if (!rst_n || start_pulse || soft_clr) begin
    rd_left <= 0;
    wr_left <= 0;
  end else begin
    if (rd_start)
      rd_left <= int'(rd_rows) * int'(rd_rwords) + int'(delay_rng[3:0]) + 1;
    else if (rd_busy) begin
      if (rd_abort && rd_left > 4) rd_left <= 3;
      // -3 giữ LOAD_A của job REUSE_B để R_RB rơi đúng chu kỳ pe_done của job trước.
      else if (hold_write == -3 && rd_left == 2 && rd_dst == DST_A &&
               d[fetch_idx][6][2] && pe_left >= 3)
        rd_left <= pe_left == 3 ? 1 : 2;
      else rd_left <= rd_left - 1;
    end
    if (wr_start) begin
      // -1 tạo hai lỗi cùng cạnh. -2 tạo lỗi ghi đúng cạnh cấp COMPUTE(1).
      wr_left <= hold_write inside {-1, -2} ? 4096 :
                 int'(wr_rows) * int'(wr_rwords) + int'(delay_rng[7:4]) + 1 +
                 (hold_write > 0 ? hold_write : 0);
    end else if (wr_busy) begin
      if (wr_abort && wr_left > 4) wr_left <= 3;
      else if (hold_write == -1 && rd_bad && rd_left == 2) wr_left <= 1;
      else if (hold_write == -2 && rd_done && fetch_idx == 1 && rd_dst == DST_B)
        wr_left <= 2;
      else wr_left <= wr_left - 1;
    end
  end
end
`endif
assign pe_busy = pe_left != 0;
assign pe_done = pe_left == 1 && !soft_clr;

function automatic int compute_cycles(input logic [31:0] dim);
  int m, k, tiles;
  m = int'(dim[7:0]);
  k = int'(dim[23:16]);
  tiles = ((m+7)/8) * ((int'(dim[15:8])+7)/8);
  return (tiles-1) * (k > 8 ? k : 8) + k + 8 + (m-1)%8 + 4 + 3;
endfunction

always @(posedge clk) begin
  if (!rst_n) delay_rng <= seed == 0 ? 1 : seed;
  else delay_rng <= {delay_rng[30:0], delay_rng[31]^delay_rng[21]^delay_rng[1]^delay_rng[0]};
  if (!rst_n || start_pulse || soft_clr) begin
    pe_left <= 0;
    fetch_idx <= -1;
    store_idx <= 0;
    fetching <= 0;
    rd_bad <= 0;
    wr_bad <= 0;
  end else begin
    if (rd_start) begin
      fetching <= rd_dst == DST_DESC;
      if (rd_dst == DST_DESC) fetch_idx <= fetch_idx + 1;
      rd_bad <= fail_read == 4 * (fetch_idx + int'(rd_dst == DST_DESC)) + int'(rd_dst);
    end
    if (wr_start) begin
      wr_bad <= store_idx == fail_write;
      store_idx <= store_idx + 1;
    end
    if (pe_start) pe_left <= compute_cycles(comp_dim);
    else if (pe_busy) pe_left <= pe_left - 1;
  end
end
