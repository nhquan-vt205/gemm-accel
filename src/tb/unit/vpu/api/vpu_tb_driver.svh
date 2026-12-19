// =============================================================================
// api/vpu_tb_driver.svh — Reset, Soft Clear, Cấu hình & Driver Luồng hàng VPU
// Được `include bên trong module tb_gemm_vpu
// =============================================================================

  task automatic step_cycles(input int n);
    repeat (n) @(posedge clk);
  endtask

  // ---------------------------------------------------------------------------
  // Reset bất đồng bộ (kiểm async clear trước posedge nếu check_async = 1)
  // ---------------------------------------------------------------------------
  task automatic apply_reset(input int hold_cycles = 3, input bit check_async = 1'b1);
    proto_chk_en = 1'b0;
    @(negedge clk);
    #1;
    rst_n         = 1'b0;
    i_soft_clr    = 1'b0;
    i_row_valid   = 1'b0;
    i_row_idx     = 5'd0;
    i_row_col     = 5'd0;
    i_row_data    = '0;
    i_row_mask    = '0;
    #1;

    if (check_async) begin
      check_cond(o_c_wr_en === 1'b0, "async_rst_wr_en", "rst_n=0 (pre-posedge)",
                 $sformatf("o_c_wr_en exp=0 act=%b", o_c_wr_en));
      check_cond(o_bias_rd_en === 1'b0, "async_rst_bias_rd", "rst_n=0 (pre-posedge)",
                 $sformatf("o_bias_rd_en exp=0 act=%b", o_bias_rd_en));
    end

    step_cycles(hold_cycles);
    @(negedge clk);
    #1;
    rst_n = 1'b1;
    @(posedge clk);
    proto_chk_en = 1'b1;
  endtask

  // ---------------------------------------------------------------------------
  // Đặt cấu hình job (chỉ gọi khi pipeline đang rỗng để tuân thủ AS-04)
  // ---------------------------------------------------------------------------
  task automatic set_cfg(input vpu_cfg_t cfg);
    @(negedge clk);
    #1;
    i_post_en     = cfg.post_en;
    i_relu_en     = cfg.relu_en;
    i_quant_m0    = cfg.m0;
    i_quant_shift = cfg.sh;
  endtask

  // ---------------------------------------------------------------------------
  // Phát 1 đoạn hàng vào VPU (không tốn chu kỳ thừa -> hỗ trợ back-to-back 0 gap)
  // ---------------------------------------------------------------------------
  task automatic drive_segment(
    input  logic [4:0]      row,
    input  logic [4:0]      col,
    input  logic [P-1:0]    mask,
    input  logic [32*P-1:0] data,
    output int              issue_cyc,
    input  bit              record_in = 1'b1
  );
    vpu_in_rec_t rec;
    @(negedge clk);
    #1;
    i_row_valid = 1'b1;
    i_row_idx   = row;
    i_row_col   = col;
    i_row_mask  = mask;
    i_row_data  = data;
    @(posedge clk);
    issue_cyc = cyc;
    if (record_in) begin
      rec.row   = row;
      rec.col   = col;
      rec.mask  = mask;
      rec.data  = data;
      rec.cycle = issue_cyc;
      in_log.push_back(rec);
    end
  endtask

  // ---------------------------------------------------------------------------
  // Hạ i_row_valid và chèn n chu kỳ trống (bubble)
  // ---------------------------------------------------------------------------
  task automatic drive_idle_cycles(input int n);
    if (n <= 0) return;
    @(negedge clk);
    #1;
    i_row_valid = 1'b0;
    i_row_idx   = 5'd0;
    i_row_col   = 5'd0;
    i_row_mask  = '0;
    i_row_data  = '0;
    step_cycles(n);
  endtask

  // ---------------------------------------------------------------------------
  // Kết thúc luồng và chờ pipeline xả hết (LAT + extra chu kỳ)
  // ---------------------------------------------------------------------------
  task automatic finish_stream(input int drain_extra = 2);
    drive_idle_cycles(LAT + drain_extra);
  endtask

  // ---------------------------------------------------------------------------
  // Phát xung i_soft_clr đồng bộ dài 1 chu kỳ
  // ---------------------------------------------------------------------------
  task automatic pulse_soft_clr(
    input string           tag,
    input bit              with_row_valid = 1'b0,
    input logic [4:0]      row  = 5'd0,
    input logic [4:0]      col  = 5'd0,
    input logic [P-1:0]    mask = 8'hFF,
    input logic [32*P-1:0] data = '0
  );
    @(negedge clk);
    #1;
    i_soft_clr  = 1'b1;
    i_row_valid = with_row_valid;
    i_row_idx   = row;
    i_row_col   = col;
    i_row_mask  = mask;
    i_row_data  = data;
    @(posedge clk);

    @(negedge clk);
    #1;
    i_soft_clr  = 1'b0;
    i_row_valid = 1'b0;
    i_row_idx   = 5'd0;
    i_row_col   = 5'd0;
    i_row_mask  = '0;
    i_row_data  = '0;
    #1;
    check_cond(o_c_wr_en === 1'b0, tag, "after i_soft_clr",
               $sformatf("o_c_wr_en exp=0 act=%b", o_c_wr_en));
  endtask
