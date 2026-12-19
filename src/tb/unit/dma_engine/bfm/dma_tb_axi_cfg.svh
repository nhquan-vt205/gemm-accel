// =============================================================================
// bfm/dma_tb_axi_cfg.svh — Cấu hình Timing Profiles & Fault Injection cho AXI4 BFM
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Biến cấu hình trễ (Timing) và tiêm lỗi (Fault Injection)
  // ---------------------------------------------------------------------------
  int cfg_ar_mode      = AXI_FIXED;
  int cfg_ar_delay     = 0;     // số chu kỳ giữ arready=0 khi AXI_FIXED
  int cfg_ar_ready_pct = 100;   // xác suất arready=1 (%) khi AXI_RAND

  int cfg_r_mode       = AXI_FIXED;
  int cfg_r_lat        = 0;     // số chu kỳ trễ từ AR hs tới beat R đầu (0 = chu kỳ kế)
  int cfg_r_gap        = 0;     // số chu kỳ trống giữa hai beat R liên tiếp
  int cfg_r_valid_pct  = 100;   // xác suất rvalid=1 (%) khi AXI_RAND

  int cfg_aw_mode      = AXI_FIXED;
  int cfg_aw_delay     = 0;
  int cfg_aw_ready_pct = 100;

  int cfg_w_mode       = AXI_FIXED;
  int cfg_w_delay      = 0;
  int cfg_w_ready_pct  = 100;

  int cfg_b_mode       = AXI_FIXED;
  int cfg_b_delay      = 0;     // số chu kỳ trễ sau khi đủ AW & WLAST (0 = chu kỳ kế)
  int cfg_b_max_delay  = 4;     // trễ ngẫu nhiên tối đa khi AXI_RAND

  // Cấu hình tiêm lỗi
  bit         flt_rresp_en    = 1'b0;
  int         flt_rresp_burst = -1;
  int         flt_rresp_beat  = -1;
  logic [1:0] flt_rresp_val   = 2'b10;

  bit         flt_rlast_en    = 1'b0;
  int         flt_rlast_burst = -1;
  int         flt_rlast_beat  = -1; // vị trí beat bật rlast=1 (< nb-1: sớm, > nb-1: muộn)

  bit         flt_bresp_en    = 1'b0;
  int         flt_bresp_burst = -1;
  logic [1:0] flt_bresp_val   = 2'b10;

  // ---------------------------------------------------------------------------
  // 2. API cấu hình Fault Injection & AXI Timing Profiles
  // ---------------------------------------------------------------------------
  task automatic clear_faults();
    flt_rresp_en    = 1'b0;
    flt_rresp_burst = -1;
    flt_rresp_beat  = -1;
    flt_rresp_val   = 2'b10;
    flt_rlast_en    = 1'b0;
    flt_rlast_burst = -1;
    flt_rlast_beat  = -1;
    flt_bresp_en    = 1'b0;
    flt_bresp_burst = -1;
    flt_bresp_val   = 2'b10;
  endtask

  task automatic set_rd_rresp_fault(
    input int         burst_idx,
    input int         beat_idx,
    input logic [1:0] resp_val
  );
    flt_rresp_en    = 1'b1;
    flt_rresp_burst = burst_idx;
    flt_rresp_beat  = beat_idx;
    flt_rresp_val   = resp_val;
  endtask

  task automatic set_rd_rlast_fault(
    input int burst_idx,
    input int rlast_at_beat
  );
    flt_rlast_en    = 1'b1;
    flt_rlast_burst = burst_idx;
    flt_rlast_beat  = rlast_at_beat;
  endtask

  task automatic set_wr_bresp_fault(
    input int         burst_idx,
    input logic [1:0] resp_val
  );
    flt_bresp_en    = 1'b1;
    flt_bresp_burst = burst_idx;
    flt_bresp_val   = resp_val;
  endtask

  task automatic set_axi_fixed(
    input int ar_delay = 0,
    input int r_lat    = 0,
    input int r_gap    = 0,
    input int aw_delay = 0,
    input int w_delay  = 0,
    input int b_delay  = 0,
    input bit sync_cyc = 1'b1
  );
    cfg_ar_mode  = AXI_FIXED;
    cfg_ar_delay = ar_delay;
    cfg_r_mode   = AXI_FIXED;
    cfg_r_lat    = r_lat;
    cfg_r_gap    = r_gap;
    cfg_aw_mode  = AXI_FIXED;
    cfg_aw_delay = aw_delay;
    cfg_w_mode   = AXI_FIXED;
    cfg_w_delay  = w_delay;
    cfg_b_mode   = AXI_FIXED;
    cfg_b_delay  = b_delay;
    cfg_spm_wr_stall_en = 1'b0;
    if (sync_cyc) @(posedge clk);
  endtask

  task automatic set_axi_random(
    input int ar_ready_pct = 60,
    input int r_valid_pct  = 70,
    input int aw_ready_pct = 60,
    input int w_ready_pct  = 70,
    input int b_max_delay  = 4,
    input bit sync_cyc     = 1'b1
  );
    cfg_ar_mode      = AXI_RAND;
    cfg_ar_ready_pct = ar_ready_pct;
    cfg_r_mode       = AXI_RAND;
    cfg_r_valid_pct  = r_valid_pct;
    cfg_aw_mode      = AXI_RAND;
    cfg_aw_ready_pct = aw_ready_pct;
    cfg_w_mode       = AXI_RAND;
    cfg_w_ready_pct  = w_ready_pct;
    cfg_b_mode       = AXI_RAND;
    cfg_b_max_delay  = b_max_delay;
    cfg_spm_wr_stall_en = 1'b0;
    if (sync_cyc) @(posedge clk);
  endtask

  task automatic set_axi_profile(input int profile, input bit sync_cyc = 1'b1);
    case (profile)
      0: set_axi_fixed(0, 0, 0, 0, 0, 0, sync_cyc);             // 0-stall 1 beat/cyc
      1: set_axi_random(65, 75, 65, 75, 4, sync_cyc);           // balanced random stalls
      2: set_axi_random(35, 45, 35, 45, 6, sync_cyc);           // heavy random stalls
      3: set_axi_random(60, 70, 15, 90, 3, sync_cyc);           // W-before-AW stress
      4: set_axi_random(60, 70, 90, 20, 4, sync_cyc);           // WFIFO-full credit stress
      default: set_axi_random(60, 70, 60, 70, 4, sync_cyc);
    endcase
  endtask
