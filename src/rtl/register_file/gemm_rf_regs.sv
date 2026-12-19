// =============================================================================
// gemm_rf_regs.sv — giải mã thanh ghi, trạng thái tác vụ và mux đọc của Register File
// Spec : docs/modules/register_file/gemm_register_file_spec.pdf, mục 2 (Đặc tả thanh ghi) và mục 5 (Thanh ghi)
//
// Nhận lệnh ghi đã bắt tay xong từ gemm_axil_slave (wr_fire/wr_addr/wr_data/wr_strb) và trả giá trị đọc
// tổ hợp theo rd_addr (trạng thái đầu chu kỳ). Địa chỉ ở dạng chỉ số word = byte offset [11:2].
//   CTRL (W)        START = bit 2, SOFT_RESET = bit 1 (thắng START), chỉ khi wstrb[0] = 1; đọc 0
//   STATUS (RO)     {24'b0, ERR_CODE, 1'b0, ERROR, BUSY, DONE}; i_soft_busy = 1 thì đọc 0x0000_0002
//   HW_CONFIG (RO)  {SPEC_VER, 8'h00, MAX_DIM, P}
//   PERF_* (RO)     từ gemm_rf_perf
//   DESC_PTR (RW)   ghi theo byte strobe, kể cả khi bận; soft reset giữ nguyên
//   ERR_DESC_ADDR, DESC_DONE_CNT (RO): đọc thẳng cổng vào
// Offset khác (kể cả dự trữ): ghi bị bỏ qua, đọc 0.
// Ưu tiên khi cùng chu kỳ: i_soft_clr > chấp nhận START > i_done_pulse / i_err_pulse.
// =============================================================================
module gemm_rf_regs #(
  parameter int P = 8
) (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_soft_clr,
  // ---- từ gemm_axil_slave
  input  logic        wr_fire,
  input  logic [9:0]  wr_addr,
  input  logic [31:0] wr_data,
  input  logic [3:0]  wr_strb,
  input  logic [9:0]  rd_addr,
  output logic [31:0] rd_data,
  // ---- Register File -> FSM
  output logic        o_start_pulse,
  output logic        o_soft_req,
  output logic [31:0] o_cfg_desc_ptr,
  // ---- FSM -> Register File
  input  logic        i_soft_busy,
  input  logic        i_done_pulse,
  input  logic        i_err_pulse,
  input  logic [3:0]  i_err_code,
  input  logic [31:0] i_err_desc_addr,
  input  logic [31:0] i_desc_done_cnt,
  // ---- sang / từ gemm_rf_perf
  output logic        o_busy,
  output logic        o_perf_clr,
  input  logic [31:0] i_perf_total,
  input  logic [31:0] i_perf_load,
  input  logic [31:0] i_perf_comp,
  input  logic [31:0] i_perf_store
);

  // Chỉ số word của từng thanh ghi, lấy từ offset trong gemm_pkg
  localparam logic [9:0] W_CTRL      = gemm_pkg::REG_CTRL[11:2];
  localparam logic [9:0] W_STATUS    = gemm_pkg::REG_STATUS[11:2];
  localparam logic [9:0] W_HW_CONFIG = gemm_pkg::REG_HW_CONFIG[11:2];
  localparam logic [9:0] W_PERF_TOT  = gemm_pkg::REG_PERF_TOTAL[11:2];
  localparam logic [9:0] W_PERF_LD   = gemm_pkg::REG_PERF_LOAD[11:2];
  localparam logic [9:0] W_PERF_CMP  = gemm_pkg::REG_PERF_COMPUTE[11:2];
  localparam logic [9:0] W_PERF_ST   = gemm_pkg::REG_PERF_STORE[11:2];
  localparam logic [9:0] W_DESC_PTR  = gemm_pkg::REG_DESC_PTR[11:2];
  localparam logic [9:0] W_ERR_ADDR  = gemm_pkg::REG_ERR_DESC_ADDR[11:2];
  localparam logic [9:0] W_DONE_CNT  = gemm_pkg::REG_DESC_DONE_CNT[11:2];

  localparam logic [31:0] HW_CONFIG = {gemm_pkg::SPEC_VER, 8'h00, 8'(gemm_pkg::MAX_DIM), 8'(P)};

  logic [31:0] desc_ptr;
  logic        busy_flag;
  logic        done_flag;
  logic        err_flag;
  logic [3:0]  err_code;
  logic [31:0] status;

  // ---------------------------------------------------------------------------
  // Giải mã lệnh ghi CTRL và quyết định chấp nhận
  // ---------------------------------------------------------------------------
  logic ctrl_wr;
  logic soft_cmd;
  logic start_cmd;
  logic idle;
  logic accept;

  assign ctrl_wr   = wr_fire && (wr_addr == W_CTRL) && wr_strb[0];
  assign soft_cmd  = ctrl_wr && wr_data[1];
  assign start_cmd = ctrl_wr && wr_data[2] && !wr_data[1];            // SOFT_RESET thắng START
  assign idle      = !busy_flag && !i_soft_busy && !o_soft_req;
  assign accept    = start_cmd && idle && !i_soft_clr;                // i_soft_clr thắng chấp nhận

  assign o_busy     = busy_flag;
  assign o_perf_clr = accept || i_soft_clr;

  // ---------------------------------------------------------------------------
  // Thanh ghi và cờ trạng thái
  // ---------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      desc_ptr       <= 32'd0;
      o_cfg_desc_ptr <= 32'd0;
      busy_flag      <= 1'b0;
      done_flag      <= 1'b0;
      err_flag       <= 1'b0;
      err_code       <= 4'd0;
      o_start_pulse  <= 1'b0;
      o_soft_req     <= 1'b0;
    end else begin
      o_start_pulse <= accept;
      o_soft_req    <= soft_cmd;

      // DESC_PTR: ghi theo byte strobe, kể cả khi đang bận (chỉ có hiệu lực ở lần chấp nhận kế tiếp)
      if (wr_fire && wr_addr == W_DESC_PTR) begin
        for (int b = 0; b < 4; b++)
          if (wr_strb[b]) desc_ptr[8*b +: 8] <= wr_data[8*b +: 8];
      end

      if (i_soft_clr) begin
        busy_flag <= 1'b0;
        done_flag <= 1'b0;
        err_flag  <= 1'b0;
        err_code  <= 4'd0;
      end else if (accept) begin
        o_cfg_desc_ptr <= desc_ptr;
        busy_flag      <= 1'b1;
        done_flag      <= 1'b0;
        err_flag       <= 1'b0;
        err_code       <= 4'd0;
      end else begin
        if (i_done_pulse) begin
          done_flag <= 1'b1;
          busy_flag <= 1'b0;
        end
        if (i_err_pulse) begin
          err_flag  <= 1'b1;
          err_code  <= i_err_code;
          busy_flag <= 1'b0;
        end
      end
    end
  end

  // ---------------------------------------------------------------------------
  // Mux đọc (tổ hợp theo rd_addr, giá trị đầu chu kỳ)
  // ---------------------------------------------------------------------------
  assign status = i_soft_busy ? 32'h0000_0002
                              : {24'd0, err_code, 1'b0, err_flag, busy_flag, done_flag};

  always_comb begin
    case (rd_addr)
      W_STATUS:    rd_data = status;
      W_HW_CONFIG: rd_data = HW_CONFIG;
      W_PERF_TOT:  rd_data = i_perf_total;
      W_PERF_LD:   rd_data = i_perf_load;
      W_PERF_CMP:  rd_data = i_perf_comp;
      W_PERF_ST:   rd_data = i_perf_store;
      W_DESC_PTR:  rd_data = desc_ptr;
      W_ERR_ADDR:  rd_data = i_err_desc_addr;
      W_DONE_CNT:  rd_data = i_desc_done_cnt;
      default:     rd_data = 32'd0;   // CTRL, vùng dự trữ và mọi offset khác
    endcase
  end

`ifdef SIM
  // ---------------------------------------------------------------------------
  // Assertion bắt buộc của spec (bảng "Danh sách assertion của gemm_register_file"):
  // AS-03 .. AS-06, AS-08, AS-09 ở đây; AS-01, AS-02, AS-07 trong gemm_axil_slave; AS-10 trong gemm_register_file.
  // ---------------------------------------------------------------------------
  /* verilator lint_off SYNCASYNCNET */

  // AS-03: o_start_pulse -> busy_flag = 0 ở chu kỳ trước
  p_as03: assert property (
    @(posedge clk) disable iff (!rst_n)
    o_start_pulse |-> !$past(busy_flag)
  ) else $error("TEST FAILED: [gemm_register_file AS-03] o_start_pulse while busy_flag was 1");

  // AS-04: tối đa một trong STATUS[0] (DONE), STATUS[1] (BUSY), STATUS[2] (ERROR)
  p_as04: assert property (
    @(posedge clk) disable iff (!rst_n)
    $onehot0(status[2:0])
  ) else $error("TEST FAILED: [gemm_register_file AS-04] STATUS[2:0]=%b has more than one flag", status[2:0]);

  // AS-05: busy_flag -> o_cfg_desc_ptr không đổi.
  // Thêm $past(busy_flag): ở cạnh chấp nhận, busy_flag lên 1 và bản chụp đổi cùng lúc, nên ở chu kỳ
  // ngay sau đó busy_flag = 1 mà $stable vẫn so với giá trị trước khi chụp. Không có điều kiện này,
  // viết nguyên văn "busy_flag -> $stable" sẽ báo sai ở mỗi lần START.
  p_as05: assert property (
    @(posedge clk) disable iff (!rst_n)
    (busy_flag && $past(busy_flag)) |-> $stable(o_cfg_desc_ptr)
  ) else $error("TEST FAILED: [gemm_register_file AS-05] o_cfg_desc_ptr changed while busy");

  // AS-06: giả thiết về FSM: i_done_pulse / i_err_pulse chỉ đến khi busy_flag = 1
  p_as06: assert property (
    @(posedge clk) disable iff (!rst_n)
    (i_done_pulse || i_err_pulse) |-> busy_flag
  ) else $error("TEST FAILED: [gemm_register_file AS-06] done/err pulse while not busy");

  // D-23: i_done_pulse và i_err_pulse không bao giờ cùng chu kỳ (giả thiết về FSM)
  p_d23: assert property (
    @(posedge clk) disable iff (!rst_n)
    !(i_done_pulse && i_err_pulse)
  ) else $error("TEST FAILED: [gemm_register_file D-23] i_done_pulse and i_err_pulse in the same cycle");

  // AS-08: o_start_pulse và o_soft_req không cùng chu kỳ
  p_as08: assert property (
    @(posedge clk) disable iff (!rst_n)
    !(o_start_pulse && o_soft_req)
  ) else $error("TEST FAILED: [gemm_register_file AS-08] o_start_pulse and o_soft_req in the same cycle");

  // AS-09: STATUS[7:4] <= 4; STATUS[7:4] != 0 -> STATUS[2] = 1
  p_as09: assert property (
    @(posedge clk) disable iff (!rst_n)
    (status[7:4] <= 4'd4) && ((status[7:4] == 4'd0) || status[2])
  ) else $error("TEST FAILED: [gemm_register_file AS-09] STATUS=0x%08h: bad ERR_CODE", status);

  /* verilator lint_on SYNCASYNCNET */
`endif

endmodule
