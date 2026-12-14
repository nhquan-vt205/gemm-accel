// =============================================================================
// gemm_dma_agen.sv — Bộ sinh địa chỉ DRAM/scratchpad và cắt burst AXI
// Spec: docs/modules/dma_engine/gemm_dma_engine_spec.pdf (mục 3.2)
// =============================================================================
module gemm_dma_agen #(
  parameter int MAX_BURST_BEATS = 16
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_soft_clr,
  input  logic        i_load,
  input  logic [31:0] i_base,
  input  logic [5:0]  i_rows,
  input  logic [5:0]  i_rwords,
  input  logic [15:0] i_stride,
  input  logic        i_wide,
  output logic        o_has_burst,
  output logic [31:0] o_burst_addr,
  output logic [8:0]  o_burst_beats,
  input  logic        i_burst_next,
  input  logic        i_word_next,
  output logic [9:0]  o_spm_addr,
  output logic [3:0]  o_word_idx
);

  localparam logic [10:0] MAX_BEATS_11 = 11'(MAX_BURST_BEATS);

  // ---- Thanh ghi nội bộ (bảng 5-3) ----
  logic [31:0] seg_base;
  logic [31:0] cur_addr;
  logic [10:0] seg_left;
  logic [10:0] seg_len;
  logic [5:0]  segs_left;
  logic [4:0]  r;
  logic [4:0]  w;

  // ---- Tham số lệnh đã chốt ----
  logic [15:0] stride;
  logic [5:0]  rwords;
  logic        wide;

  // ---- Tính số beat của burst: min(rem, MAX_BURST_BEATS, 1024 - a[11:2]) ----
  function automatic logic [8:0] calc_beats(
    input logic [9:0]  a_page_word,
    input logic [10:0] rem
  );
    logic [10:0] to_4k;
    logic [10:0] m1;
    to_4k = 11'd1024 - {1'b0, a_page_word};
    m1    = (rem < MAX_BEATS_11) ? rem : MAX_BEATS_11;
    return (m1 < to_4k) ? m1[8:0] : to_4k[8:0];
  endfunction

  // ---- Tổ hợp phục vụ nạp lệnh và bước burst ----
  logic        is_contig;
  logic [10:0] load_seg_len;
  logic [10:0] nb_ext;
  logic [10:0] rem_after_burst;
  logic [31:0] next_burst_addr;
  logic [31:0] next_seg_base;

  assign is_contig       = (i_stride == {8'd0, i_rwords, 2'b00});
  assign load_seg_len    = is_contig ? 11'(12'(i_rows) * 12'(i_rwords)) : {5'd0, i_rwords};
  assign nb_ext          = {2'b00, o_burst_beats};
  assign rem_after_burst = seg_left - nb_ext;
  assign next_burst_addr = cur_addr + {21'd0, o_burst_beats, 2'b00};
  assign next_seg_base   = seg_base + {16'd0, stride};

  // ---- Thanh ghi dữ liệu địa chỉ (D-21: không có reset) ----
  always_ff @(posedge clk) begin
    if (i_load) begin
      seg_base <= i_base;
      cur_addr <= i_base;
    end else if (i_burst_next) begin
      if (seg_left > nb_ext) begin
        cur_addr <= next_burst_addr;
      end else if (segs_left > 6'd1) begin
        seg_base <= next_seg_base;
        cur_addr <= next_seg_base;
      end
    end
  end

  // ---- Thanh ghi trạng thái, bộ đếm và cấu hình (D-21: có reset) ----
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      seg_left      <= 11'd0;
      seg_len       <= 11'd0;
      segs_left     <= 6'd0;
      o_burst_beats <= 9'd0;
      o_has_burst   <= 1'b0;
      r             <= 5'd0;
      w             <= 5'd0;
      stride        <= 16'd0;
      rwords        <= 6'd0;
      wide          <= 1'b0;
    end else if (i_soft_clr) begin
      seg_left      <= 11'd0;
      seg_len       <= 11'd0;
      segs_left     <= 6'd0;
      o_burst_beats <= 9'd0;
      o_has_burst   <= 1'b0;
      r             <= 5'd0;
      w             <= 5'd0;
      stride        <= 16'd0;
      rwords        <= 6'd0;
      wide          <= 1'b0;
    end else begin
      if (i_load) begin
        seg_len       <= load_seg_len;
        seg_left      <= load_seg_len;
        segs_left     <= is_contig ? 6'd1 : i_rows;
        o_burst_beats <= calc_beats(i_base[11:2], load_seg_len);
        o_has_burst   <= 1'b1;
        r             <= 5'd0;
        w             <= 5'd0;
        stride        <= i_stride;
        rwords        <= i_rwords;
        wide          <= i_wide;
      end else begin
        if (i_burst_next) begin
          if (seg_left > nb_ext) begin
            seg_left      <= rem_after_burst;
            o_burst_beats <= calc_beats(next_burst_addr[11:2], rem_after_burst);
          end else if (segs_left > 6'd1) begin
            seg_left      <= seg_len;
            segs_left     <= segs_left - 6'd1;
            o_burst_beats <= calc_beats(next_seg_base[11:2], seg_len);
          end else begin
            o_has_burst   <= 1'b0;
          end
        end

        if (i_word_next) begin
          if ({1'b0, w} == (rwords - 6'd1)) begin
            w <= 5'd0;
            r <= r + 5'd1;
          end else begin
            w <= w + 5'd1;
          end
        end
      end
    end
  end

  assign o_burst_addr = cur_addr;
  assign o_spm_addr   = wide ? {r, w} : {2'b00, r, w[2:0]};
  assign o_word_idx   = w[3:0];

endmodule
