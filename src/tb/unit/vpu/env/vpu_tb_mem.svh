// =============================================================================
// env/vpu_tb_mem.svh — Mô hình bộ nhớ BIAS SRAM, Buffer C SRAM & Log Queues
// Được `include bên trong module tb_gemm_vpu
// =============================================================================

  localparam logic [31:0] C_SENTINEL    = 32'hA55A_C33C;
  localparam logic [7:0]  C_SENTINEL_B0 = 8'h3C;
  localparam logic [7:0]  C_SENTINEL_B1 = 8'hC3;
  localparam logic [7:0]  C_SENTINEL_B2 = 8'h5A;
  localparam logic [7:0]  C_SENTINEL_B3 = 8'hA5;
  localparam logic [31:0] BIAS_POISON   = 32'hDEAD_BEEF;

  // Buffer BIAS: 32 phần tử INT32 (1 word/cột j = 0..31)
  logic [31:0] bias_mem [0:31];
  bit          bias_valid [0:31];
  bit          bias_poison_en = 1'b1;  // Đưa giá trị độc khi !o_bias_rd_en hoặc !bias_valid[j]

  // Buffer C: 32 hàng x 32 word = 1024 word (địa chỉ {row[4:0], word_idx[4:0]})
  logic [31:0] c_sram [0:1023];
  int          c_wr_word_cnt [0:1023];      // Đếm số lần ghi word (INT32)
  int          c_wr_byte_cnt [0:1023][0:3]; // Đếm số lần ghi từng byte (INT8)

  // Hàng đợi log giao dịch
  vpu_in_rec_t  in_log[$];
  vpu_wr_rec_t  wr_log[$];
  bias_rd_rec_t bias_rd_log[$];

  task automatic bias_clear_all(input logic [31:0] fill_val = 32'd0);
    for (int j = 0; j < 32; j++) begin
      bias_mem[j]   = fill_val;
      bias_valid[j] = 1'b0;
    end
  endtask

  task automatic bias_set(input int j, input logic [31:0] val);
    bias_mem[j]   = val;
    bias_valid[j] = 1'b1;
  endtask

  task automatic c_sram_clear(input logic [31:0] fill_val = C_SENTINEL);
    for (int idx = 0; idx < 1024; idx++) begin
      c_sram[idx]        = fill_val;
      c_wr_word_cnt[idx] = 0;
      for (int b = 0; b < 4; b++) begin
        c_wr_byte_cnt[idx][b] = 0;
      end
    end
  endtask

  task automatic clear_vpu_logs();
    in_log.delete();
    wr_log.delete();
    bias_rd_log.delete();
  endtask
