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

  function automatic bit is_perf(input logic [31:0] addr);
    return addr[11:2] inside {R_PERF_TOT[11:2], R_PERF_LD[11:2], R_PERF_CMP[11:2], R_PERF_ST[11:2]};
  endfunction

  // AXI chỉ có một lần đọc đang chờ. Giữ bản chụp qua stall và soft clear.
  bit          m_perf_pending = 1'b0;
  logic [31:0] m_perf_addr, m_perf_data;

  always @(posedge clk) begin : perf_model
    logic cur_busy;
    if (!rst_n) begin
      m_perf_pending <= 1'b0;
      m_total = 32'd0; m_load = 32'd0; m_comp = 32'd0; m_store = 32'd0; m_busy = 1'b0;
    end else begin
      // o_start_pulse = 1 ở chu kỳ đầu tiên busy_flag = 1; bộ đếm đã bị xóa ở cạnh chấp nhận ngay trước đó
      cur_busy = m_busy | o_start_pulse;
      if (o_start_pulse) begin
        m_total = 32'd0; m_load = 32'd0; m_comp = 32'd0; m_store = 32'd0;
      end

      // Đọc trạng thái đầu chu kỳ. START ở cạnh trước đã xóa PERF, còn
      // i_soft_clr và phép tăng tại cạnh AR chỉ có hiệu lực sau lần chụp này.
      if (s_axi_arvalid && s_axi_arready) begin
        m_perf_pending <= is_perf(s_axi_araddr);
        m_perf_addr    <= s_axi_araddr;
        case (s_axi_araddr[11:2])
          R_PERF_TOT[11:2]: m_perf_data <= m_total;
          R_PERF_LD[11:2]:  m_perf_data <= m_load;
          R_PERF_CMP[11:2]: m_perf_data <= m_comp;
          R_PERF_ST[11:2]:  m_perf_data <= m_store;
          default:          m_perf_data <= 32'd0;
        endcase
      end else if (s_axi_rvalid && s_axi_rready) begin
        m_perf_pending <= 1'b0;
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
