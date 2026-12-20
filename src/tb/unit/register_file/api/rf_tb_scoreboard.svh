// =============================================================================
// api/rf_tb_scoreboard.svh — Đọc-và-so, đếm xung output, kiểm giao diện slave -> regs & kiểm cuối test
// Được `include bên trong module tb_gemm_register_file
//
// Luật WB-01/WB-02 là white-box: nhìn giao diện nội bộ dut.wr_fire/wr_addr/wr_data/wr_strb giữa
// gemm_axil_slave và gemm_rf_regs. Mọi luật mức port nằm trong sva/rf_sva_checker.sv (black-box).
// =============================================================================

  typedef struct packed {
    logic [9:0]  addr;
    logic [31:0] data;
    logic [3:0]  strb;
  } wr_exp_t;

  wr_exp_t exp_q[$];              // lệnh ghi đã gửi, chờ wr_fire

  int n_fire      = 0;
  int n_b_hs      = 0;
  int n_b_dropped = 0;            // B đang treo thì bị reset xóa
  int n_start     = 0;            // số chu kỳ o_start_pulse = 1
  int n_soft      = 0;            // số chu kỳ o_soft_req = 1
  int fire_cyc    = 0;            // cyc tại cạnh của wr_fire gần nhất (cùng quy ước với *_hs_cyc của BFM)

  // ---------------------------------------------------------------------------
  // 1. Theo dõi mỗi cạnh clock
  // ---------------------------------------------------------------------------
  logic prev_rst_n   = 1'b0;
  logic prev_wr_fire = 1'b0;

  always @(posedge clk) begin : sb_monitor
    wr_exp_t e;
    if (rst_n && prev_rst_n) begin
      if (m_perf_pending && s_axi_rvalid && s_axi_rready) begin
        check_eq32(m_perf_data, s_axi_rdata, "PERF@AR", $sformatf("araddr=0x%08x", m_perf_addr), "rdata");
        check_eq32(32'd0, {30'd0, s_axi_rresp}, "PERF@AR", "", "rresp");
      end
      if (o_start_pulse) n_start++;
      if (o_soft_req)    n_soft++;
      if (s_axi_bvalid && s_axi_bready) n_b_hs++;

      // WB-01: wr_fire dài 1 chu kỳ; bvalid lên ngay chu kỳ kế
      if (prev_wr_fire && !s_axi_bvalid) proto_fail("WB-01", "bvalid did not rise after wr_fire");
      if (prev_wr_fire && dut.wr_fire)   proto_fail("WB-01", "wr_fire longer than 1 cycle");

      // WB-02: mỗi wr_fire mang đúng một lệnh ghi đã gửi (addr[11:2], data, strobe), theo thứ tự
      if (dut.wr_fire) begin
        n_fire++;
        fire_cyc = cyc;
        if (exp_q.size() == 0) begin
          proto_fail("WB-02", "wr_fire without an issued write");
        end else begin
          e = exp_q.pop_front();
          if (dut.wr_addr !== e.addr || dut.wr_data !== e.data || dut.wr_strb !== e.strb)
            proto_fail("WB-02", $sformatf("wr_fire addr/data/strb exp=%03x/%08x/%x act=%03x/%08x/%x",
                                          e.addr, e.data, e.strb, dut.wr_addr, dut.wr_data, dut.wr_strb));
        end
      end
    end
    prev_rst_n   = rst_n;
    prev_wr_fire = dut.wr_fire;
  end

  // ---------------------------------------------------------------------------
  // 2. Kỳ vọng ghi & reset
  // ---------------------------------------------------------------------------
  task automatic sb_expect_write(input logic [31:0] addr, input logic [31:0] data, input logic [3:0] strb);
    wr_exp_t e;
    e.addr = addr[11:2];
    e.data = data;
    e.strb = strb;
    exp_q.push_back(e);
  endtask

  // Gọi ngay trước khi hạ rst_n: B đang treo và lệnh ghi chưa tới wr_fire bị reset xóa
  task automatic sb_on_reset();
    if (s_axi_bvalid) n_b_dropped++;
    exp_q.delete();
  endtask

  // ---------------------------------------------------------------------------
  // 3. Đọc-và-so
  // ---------------------------------------------------------------------------
  task automatic rd_is_dly(input string act, input logic [31:0] addr, input logic [31:0] expv,
                           input int ar_dly, input int r_stall, input bit r_pre);
    axi_read(addr, ar_dly, r_stall, r_pre);
    check_eq32(expv,  last_rdata,          act, $sformatf("araddr=0x%08x", addr), "rdata");
    check_eq32(32'd0, {30'd0, last_rresp}, act, $sformatf("araddr=0x%08x", addr), "rresp");
  endtask

  task automatic rd_is(input string act, input logic [31:0] addr, input logic [31:0] expv);
    rd_is_dly(act, addr, expv, 0, 0, 1'b1);
  endtask

  task automatic chk_bresp(input string act);
    check_eq32(32'd0, {30'd0, last_bresp}, act, "", "bresp");
  endtask

  // wr_fire phải đến đúng 1 chu kỳ sau bắt tay muộn hơn của AW/W
  task automatic chk_fire_latency(input string act);
    int later;
    later = (aw_hs_cyc > w_hs_cyc) ? aw_hs_cyc : w_hs_cyc;
    check_eq_int(1, fire_cyc - later, act, $sformatf("aw_hs=%0d w_hs=%0d", aw_hs_cyc, w_hs_cyc),
                 "wr_fire latency (cycles)");
  endtask

  // ---------------------------------------------------------------------------
  // 4. FIN-01: cuối test không còn lệnh ghi chờ; số wr_fire = số B nhận + số B bị reset xóa
  // ---------------------------------------------------------------------------
  task automatic sb_final();
    repeat (4) tick();
    check_eq_int(0, int'(m_perf_pending), "final", "PERF@AR", "pending PERF read");
    check_eq_int(0, exp_q.size(), "final", "FIN-01", "writes without wr_fire");
    check_eq_int(n_b_hs + n_b_dropped, n_fire, "final", "FIN-01",
                 "wr_fire count (= B received + B dropped by reset)");
  endtask
