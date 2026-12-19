// Hai bank mỗi buffer. Chọn bank ở CHECK, chỉ giữ quyền từ lúc cấp lệnh.
module gemm_bank_sb (
  input logic clk, rst_n, launch, o_soft_clr, allocate, alloc_post, alloc_reuse,
  input logic go_r, go_c, reuse_b, bank, slot_c,
  input logic [1:0] dst,
  input logic i_pe_done, o_comp_active, o_comp_post_en,
  input logic o_comp_bank_a, o_comp_bank_b, o_comp_bank_bias,
  input logic wr_running, i_wr_done, o_wr_bank,
  output logic nxt_a, nxt_b, nxt_bias, nxt_c, prev_b, bank_free, c_free
);
  localparam int NB = 2;
  logic [1:0] rcnt [0:2][0:NB-1];
  logic [NB-1:0] wcnt;
  logic [2:0] release_valid, release_bank;
  assign release_valid = {o_comp_post_en, 2'b11};
  assign release_bank = {o_comp_bank_bias, o_comp_bank_b, o_comp_bank_a};
  assign c_free = !wcnt[slot_c];
  always_comb begin
    case (dst)
      gemm_pkg::DST_A:    bank_free = rcnt[0][bank] == 0;
      gemm_pkg::DST_B:    bank_free = rcnt[1][bank] == 0;
      gemm_pkg::DST_BIAS: bank_free = rcnt[2][bank] == 0;
      default: bank_free = 1;
    endcase
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      nxt_a <= 0;
      nxt_c <= 0;
      nxt_b <= 0;
      nxt_bias <= 0;
      prev_b <= 0;
    end else if (launch || o_soft_clr) begin
      nxt_a <= 0;
      nxt_c <= 0;
      nxt_b <= 0;
      nxt_bias <= 0;
      prev_b <= 0;
    end else if (allocate) begin
      nxt_a <= !nxt_a;
      nxt_c <= !nxt_c;
      if (alloc_post) nxt_bias <= !nxt_bias;
      if (!alloc_reuse) begin
        prev_b <= nxt_b;
        nxt_b <= !nxt_b;
      end
    end
  end

  for (genvar b = 0; b < NB; b++) begin : g_bank
    logic take_c, drop_c;
    assign take_c = go_c && slot_c == b;
    assign drop_c = wr_running && i_wr_done && o_wr_bank == b;
    always_ff @(posedge clk or negedge rst_n) begin
      if (!rst_n) wcnt[b] <= 0;
      else if (launch || o_soft_clr) wcnt[b] <= 0;
      else if (take_c) wcnt[b] <= 1;
      else if (drop_c) wcnt[b] <= 0;
    end
    for (genvar x = 0; x < 3; x++) begin : g_input
      logic inc, dec;
      assign inc = (go_r || reuse_b) && dst == x && bank == b;
      assign dec = o_comp_active && i_pe_done && release_valid[x] && release_bank[x] == b;
      // R_RB và pe_done trên cùng bank B triệt tiêu nhau.
      always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) rcnt[x][b] <= 0;
        else if (launch || o_soft_clr) rcnt[x][b] <= 0;
        else if (inc && !dec) rcnt[x][b] <= rcnt[x][b] + 1'b1;
        else if (dec && !inc) rcnt[x][b] <= rcnt[x][b] - 1'b1;
      end
`ifdef SIM
      as03_inc: assert property (@(posedge clk) disable iff (!rst_n)
        inc && !dec |-> rcnt[x][b] != 3);
      as03_dec: assert property (@(posedge clk) disable iff (!rst_n)
        dec |-> rcnt[x][b] != 0);
      as04_free: assert property (@(posedge clk) disable iff (!rst_n)
        inc && !reuse_b |-> rcnt[x][b] == 0);
`endif
    end
`ifdef SIM
    as03_store: assert property (@(posedge clk) disable iff (!rst_n) drop_c |-> wcnt[b]);
    as05_compute: assert property (@(posedge clk) disable iff (!rst_n) take_c |-> !wcnt[b]);
`endif
  end
endmodule
