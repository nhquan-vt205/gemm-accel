// =============================================================================
// env/rf_tb_model.svh — Mô hình bộ đếm PERF suy từ port
// Được `include bên trong module tb_gemm_register_file
//
// Đếm lại TOTAL/LOAD/COMPUTE/STORE chỉ từ o_start_pulse, i_soft_clr, i_done_pulse, i_err_pulse, i_perf_*
// (không đọc tín hiệu nội bộ của bộ đếm). Spec: đếm mỗi chu kỳ busy_flag = 1, không tính chu kỳ chấp nhận
// START; bão hòa ở 0xFFFF_FFFF; xóa khi chấp nhận START, khi i_soft_clr và khi reset.
// =============================================================================

  logic [31:0] m_total = 32'd0;
  logic [31:0] m_load  = 32'd0;
  logic [31:0] m_comp  = 32'd0;
  logic [31:0] m_store = 32'd0;
  logic        m_busy  = 1'b0;    // busy_flag của DUT tái tạo từ port (không kể chu kỳ có o_start_pulse)

  always @(posedge clk) begin : perf_model
    logic cur_busy;
    if (!rst_n) begin
      m_total = 32'd0; m_load = 32'd0; m_comp = 32'd0; m_store = 32'd0; m_busy = 1'b0;
    end else begin
      // o_start_pulse = 1 ở chu kỳ đầu tiên busy_flag = 1; bộ đếm đã bị xóa ở cạnh chấp nhận ngay trước đó
      cur_busy = m_busy | o_start_pulse;
      if (o_start_pulse) begin
        m_total = 32'd0; m_load = 32'd0; m_comp = 32'd0; m_store = 32'd0;
      end
      if (i_soft_clr) begin
        m_total = 32'd0; m_load = 32'd0; m_comp = 32'd0; m_store = 32'd0; m_busy = 1'b0;
      end else begin
        if (cur_busy) begin
          if (m_total != 32'hFFFF_FFFF)                 m_total = m_total + 32'd1;
          if (i_perf_load  && m_load  != 32'hFFFF_FFFF) m_load  = m_load  + 32'd1;
          if (i_perf_comp  && m_comp  != 32'hFFFF_FFFF) m_comp  = m_comp  + 32'd1;
          if (i_perf_store && m_store != 32'hFFFF_FFFF) m_store = m_store + 32'd1;
        end
        m_busy = cur_busy & ~(i_done_pulse | i_err_pulse);
      end
    end
  end
