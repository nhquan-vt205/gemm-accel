// =============================================================================
// env/dma_tb_mem.svh — Mô hình bộ nhớ DRAM, Scratchpad SRAM & Hàng đợi Log
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Mảng bộ nhớ mô hình (DRAM 32-bit associative array + Scratchpad SRAM)
  // ---------------------------------------------------------------------------
  logic [31:0] dram_mem [int unsigned];
  logic [31:0] spm_a    [2][256];
  logic [31:0] spm_b    [2][256];
  logic [31:0] spm_bias [2][32];
  logic [31:0] spm_c    [2][1024];
  logic [31:0] desc_buf [16];

  // Hàng đợi ghi nhận giao dịch thực tế (xóa trước mỗi lệnh DMA)
  burst_rec_t  ar_log[$];
  burst_rec_t  aw_log[$];
  spm_wr_rec_t spm_wr_log[$];
  spm_rd_rec_t spm_rd_log[$];
  desc_rec_t   desc_log[$];

  int          rd_burst_idx = 0;
  int          wr_burst_idx = 0;

  // Cấu hình backpressure cổng ghi SPM (mặc định luôn ready = 1)
  bit          cfg_spm_wr_stall_en  = 1'b0;
  int          cfg_spm_wr_ready_pct = 100;

  // ---------------------------------------------------------------------------
  // 2. Các hàm đọc/ghi/xóa bộ nhớ và xóa log giao dịch
  // ---------------------------------------------------------------------------
  task automatic dram_write_word(input logic [31:0] addr, input logic [31:0] data);
    dram_mem[addr] = data;
  endtask

  function automatic logic [31:0] dram_read_word(input logic [31:0] addr);
    if (dram_mem.exists(addr) != 0) return dram_mem[addr];
    return 32'hCAFE_0000 ^ addr;
  endfunction

  task automatic dram_clear();
    dram_mem.delete();
  endtask

  task automatic spm_clear_all(input logic [31:0] fill = 32'hA5A5_5A5A);
    for (int b = 0; b < 2; b++) begin
      for (int i = 0; i < 256; i++) begin
        spm_a[b][i] = fill;
        spm_b[b][i] = fill;
      end
      for (int i = 0; i < 32; i++) begin
        spm_bias[b][i] = fill;
      end
      for (int i = 0; i < 1024; i++) begin
        spm_c[b][i] = fill;
      end
    end
    for (int i = 0; i < 16; i++) begin
      desc_buf[i] = fill;
    end
  endtask

  task automatic spm_c_write_word(input logic bank, input logic [9:0] addr, input logic [31:0] data);
    spm_c[bank][addr] = data;
  endtask

  function automatic logic [31:0] spm_read_word(
    input logic [1:0] buf_id,
    input logic       bank,
    input logic [9:0] addr
  );
    case (buf_id)
      DST_A:    return spm_a[bank][addr[7:0]];
      DST_B:    return spm_b[bank][addr[7:0]];
      DST_BIAS: return spm_bias[bank][addr[4:0]];
      default:  return spm_c[bank][addr];
    endcase
  endfunction

  task automatic clear_rd_logs();
    ar_log.delete();
    spm_wr_log.delete();
    desc_log.delete();
    rd_burst_idx = 0;
  endtask

  task automatic clear_wr_logs();
    aw_log.delete();
    spm_rd_log.delete();
    wr_burst_idx = 0;
  endtask
