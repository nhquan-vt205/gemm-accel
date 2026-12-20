// =============================================================================
// api/spm_tb_scoreboard.svh — exact-cycle output checker against exp.txt
// Included inside module tb_gemm_local_sram
//
// At the rising edge that ends stimulus cycle n (before NBA) the outputs of cycle n
// are compared with exp.txt line n. Only lanes / bytes the model knows are compared;
// a known lane with X fails. Context printed = request of cycle n - 1.
//   CHK-RDY  o_dw_ready = o_dr_ready = 1 every cycle
//   CHK-RV   o_dr_rvalid = expected every cycle
//   CHK-DR   o_dr_rdata on known bytes when rvalid
//   CHK-A / CHK-B / CHK-BIAS  vector read data on known lanes
// =============================================================================

  int n_chk_a = 0, n_chk_b = 0, n_chk_bias = 0, n_chk_dr = 0;

  function automatic logic [63:0] lane8_mask(input logic [7:0] m);
    for (int i = 0; i < 8; i++) lane8_mask[8*i +: 8] = {8{m[i]}};
  endfunction

  function automatic logic [255:0] lane32_mask(input logic [7:0] m);
    for (int i = 0; i < 8; i++) lane32_mask[32*i +: 32] = {32{m[i]}};
  endfunction

  function automatic logic [31:0] byte_mask(input logic [3:0] m);
    for (int i = 0; i < 4; i++) byte_mask[8*i +: 8] = {8{m[i]}};
  endfunction

  task automatic check_cycle(input int n);
    spm_exp_t e;
    spm_cmd_t q;                        // request of the previous cycle
    logic [63:0]  m64;
    logic [255:0] m256;
    logic [31:0]  m32;
    string        ln;

    e  = expq[n];
    q  = (n > 0) ? stim[n-1] : '0;
    ln = $sformatf("line=%0d", n);

    // CHK-RDY
    log_check(o_dw_ready === 1'b1 && o_dr_ready === 1'b1, "ready", ln,
              $sformatf("o_dw_ready=%b o_dr_ready=%b exp=1", o_dw_ready, o_dr_ready), 1'b1);

    // CHK-RV / CHK-DR
    if (e.rv) begin
      m32 = byte_mask(e.dr_m);
      n_chk_dr++;
      log_check(o_dr_rvalid === 1'b1 && (o_dr_rdata & m32) === (e.dr_d & m32), "C read (DMA)",
                $sformatf("%s bank=%0d addr=%0d", ln, q.dr_bank, q.dr_addr),
                $sformatf("o_dr_rvalid exp=1 act=%b o_dr_rdata exp=%08h act=%08h bytes=%04b",
                          o_dr_rvalid, e.dr_d, o_dr_rdata, e.dr_m));
    end else begin
      log_check(o_dr_rvalid === 1'b0, "rvalid", ln,
                $sformatf("o_dr_rvalid exp=0 act=%b", o_dr_rvalid), 1'b1);
    end

    // CHK-A
    if (e.a_m != '0) begin
      m64 = lane8_mask(e.a_m);
      n_chk_a++;
      log_check((o_a_rd_data & m64) === (e.a_d & m64), "A read",
                $sformatf("%s bank=%0d i0=%0d k=%0d", ln, q.cb_a, q.a_row, q.a_k),
                $sformatf("o_a_rd_data exp=%016h act=%016h lanes=%08b", e.a_d, o_a_rd_data, e.a_m));
    end

    // CHK-B
    if (e.b_m != '0) begin
      m64 = lane8_mask(e.b_m);
      n_chk_b++;
      log_check((o_b_rd_data & m64) === (e.b_d & m64), "B read",
                $sformatf("%s bank=%0d k=%0d j0=%0d", ln, q.cb_b, q.b_k, q.b_col),
                $sformatf("o_b_rd_data exp=%016h act=%016h lanes=%08b", e.b_d, o_b_rd_data, e.b_m));
    end

    // CHK-BIAS
    if (e.bias_m != '0) begin
      m256 = lane32_mask(e.bias_m);
      n_chk_bias++;
      log_check((o_bias_rd_data & m256) === (e.bias_d & m256), "BIAS read",
                $sformatf("%s bank=%0d j0=%0d", ln, q.cb_bias, q.bias_col),
                $sformatf("o_bias_rd_data exp=%064h act=%064h lanes=%08b", e.bias_d, o_bias_rd_data, e.bias_m));
    end
  endtask

  always @(posedge clk) begin
    if (proto_chk_en && sb_line >= 0) check_cycle(sb_line);
  end
