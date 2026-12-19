// =============================================================================
// api/rf_tb_driver.svh — Reset, FSM giả (lái các input i_*) & API AXI4-Lite master
// Được `include bên trong module tb_gemm_register_file
//
// Quy ước thời gian: task API trả về tại "posedge + 1 ns" (tick). TC đổi input i_* và đọc output tại đó; output
// của DUT chỉ đổi ở cạnh lên nên giá trị đọc được là giá trị của cả chu kỳ đang chạy.
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Clock & Reset bất đồng bộ
  // ---------------------------------------------------------------------------
  task automatic tick();
    @(posedge clk);
    #1;
  endtask

  // Hạ rst_n giữa chu kỳ (không trùng cạnh clock); bỏ mọi lệnh AXI đang chờ
  task automatic assert_reset();
    @(negedge clk);
    proto_chk_en = 1'b0;
    sb_on_reset();
    axil_flush();
    rst_n = 1'b0;
    #1;
  endtask

  task automatic release_reset();
    @(negedge clk);
    rst_n = 1'b1;
    tick();
    proto_chk_en = 1'b1;
  endtask

  // ---------------------------------------------------------------------------
  // 2. FSM giả: mỗi xung dài đúng 1 chu kỳ
  // ---------------------------------------------------------------------------
  task automatic pulse_done();
    i_done_pulse = 1'b1;
    tick();
    i_done_pulse = 1'b0;
  endtask

  task automatic pulse_err(input logic [3:0] code);
    i_err_pulse = 1'b1;
    i_err_code  = code;
    tick();
    i_err_pulse = 1'b0;
  endtask

  task automatic pulse_soft_clr();
    i_soft_clr = 1'b1;
    tick();
    i_soft_clr = 1'b0;
  endtask

  task automatic set_soft_busy(input bit v);
    i_soft_busy = v;
  endtask

  task automatic set_perf(input bit load, input bit comp, input bit store);
    i_perf_load  = load;
    i_perf_comp  = comp;
    i_perf_store = store;
  endtask

  // Nạp trước bộ đếm PERF bằng force (spec: "ép tín hiệu trong mô phỏng") để kiểm bão hòa; model cập nhật theo.
  // force cần nguồn là biến tĩnh, không được là đối số automatic.
  logic [31:0] pre_t, pre_l, pre_c, pre_s;
  task automatic perf_preload(input logic [31:0] t, input logic [31:0] l,
                              input logic [31:0] c, input logic [31:0] s);
    pre_t = t; pre_l = l; pre_c = c; pre_s = s;
    force dut.u_perf.cnt_total = pre_t;
    force dut.u_perf.cnt_load  = pre_l;
    force dut.u_perf.cnt_comp  = pre_c;
    force dut.u_perf.cnt_store = pre_s;
    tick();
    release dut.u_perf.cnt_total;
    release dut.u_perf.cnt_load;
    release dut.u_perf.cnt_comp;
    release dut.u_perf.cnt_store;
    m_total = t; m_load = l; m_comp = c; m_store = s;
  endtask

  // ---------------------------------------------------------------------------
  // 3. AXI4-Lite: đẩy lệnh vào BFM (không chờ)
  // ---------------------------------------------------------------------------
  task automatic axil_push_aw(input logic [31:0] addr, input int dly);
    axil_addr_req_t req;
    req.addr = addr;
    req.dly  = dly;
    aw_q.push_back(req);
    aw_issued++;
  endtask

  task automatic axil_push_w(input logic [31:0] data, input logic [3:0] strb, input int dly);
    axil_w_req_t req;
    req.data = data;
    req.strb = strb;
    req.dly  = dly;
    w_q.push_back(req);
    w_issued++;
  endtask

  task automatic axil_push_b(input int stall, input bit pre);
    axil_rsp_req_t req;
    req.stall = stall;
    req.pre   = pre;
    b_q.push_back(req);
    b_issued++;
  endtask

  task automatic axil_push_ar(input logic [31:0] addr, input int dly);
    axil_addr_req_t req;
    req.addr = addr;
    req.dly  = dly;
    ar_q.push_back(req);
    ar_issued++;
  endtask

  task automatic axil_push_r(input int stall, input bit pre);
    axil_rsp_req_t req;
    req.stall = stall;
    req.pre   = pre;
    r_q.push_back(req);
    r_issued++;
  endtask

  // Chờ mọi lệnh đã đẩy vào trên mọi kênh bắt tay xong
  task automatic axil_wait_all();
    while (aw_done < aw_issued || w_done < w_issued || b_done < b_issued ||
           ar_done < ar_issued || r_done < r_issued)
      tick();
  endtask

  // ---------------------------------------------------------------------------
  // 4. AXI4-Lite: một kênh, chờ xong
  // ---------------------------------------------------------------------------
  task automatic send_aw(input logic [31:0] addr, input int dly);
    axil_push_aw(addr, dly);
    axil_wait_all();
  endtask

  task automatic send_w(input logic [31:0] data, input logic [3:0] strb, input int dly);
    axil_push_w(data, strb, dly);
    axil_wait_all();
  endtask

  task automatic recv_b(input int stall, input bit pre);
    axil_push_b(stall, pre);
    axil_wait_all();
  endtask

  task automatic send_ar(input logic [31:0] addr, input int dly);
    axil_push_ar(addr, dly);
    axil_wait_all();
  endtask

  task automatic recv_r(input int stall, input bit pre);
    axil_push_r(stall, pre);
    axil_wait_all();
  endtask

  // AW và W cùng lúc, không nhận B (B để TC tự nhận sau)
  task automatic send_aw_w(input logic [31:0] addr, input logic [31:0] data, input logic [3:0] strb);
    axil_push_aw(addr, 0);
    axil_push_w(data, strb, 0);
    axil_wait_all();
  endtask

  // ---------------------------------------------------------------------------
  // 5. AXI4-Lite: giao dịch trọn vẹn
  // ---------------------------------------------------------------------------
  task automatic axi_write(input logic [31:0] addr, input logic [31:0] data, input logic [3:0] strb,
                           input int aw_dly, input int w_dly, input int b_stall, input bit b_pre);
    sb_expect_write(addr, data, strb);
    axil_push_aw(addr, aw_dly);
    axil_push_w(data, strb, w_dly);
    axil_push_b(b_stall, b_pre);
    axil_wait_all();
  endtask

  task automatic axi_read(input logic [31:0] addr, input int ar_dly, input int r_stall, input bit r_pre);
    axil_push_ar(addr, ar_dly);
    axil_push_r(r_stall, r_pre);
    axil_wait_all();
  endtask

  // Ghi nhanh (không trễ, bready lên trước) và kiểm bresp = OKAY
  task automatic wr32(input logic [31:0] addr, input logic [31:0] data, input logic [3:0] strb = 4'hF);
    axi_write(addr, data, strb, 0, 0, 0, 1'b1);
    check_eq32(32'd0, {30'd0, last_bresp}, "write",
               $sformatf("awaddr=0x%08x wdata=0x%08x wstrb=%b", addr, data, strb), "bresp");
  endtask

  // Ghi DESC_PTR rồi START; trả về khi đã nhận B (busy_flag = 1)
  task automatic start_job(input logic [31:0] ptr);
    wr32(R_DESC_PTR, ptr);
    wr32(R_CTRL, 32'h0000_0004);
  endtask
