// =============================================================================
// api/dma_tb_scoreboard.svh — Golden Reference & Scoreboard Kiểm tra Trọn gói
// Được `include bên trong module tb_gemm_dma_engine
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Golden Reference (tính địa chỉ SPM và danh sách burst kỳ vọng từ Spec)
  // ---------------------------------------------------------------------------
  function automatic logic [9:0] golden_spm_addr(
    input int r,
    input int w,
    input bit wide
  );
    if (wide)
      return {r[4:0], w[4:0]};
    else
      return {2'b00, r[4:0], w[2:0]};
  endfunction

  task automatic build_expected_bursts(
    input  logic [31:0] base,
    input  logic [5:0]  rows,
    input  logic [5:0]  rwords,
    input  logic [15:0] stride,
    output burst_rec_t  exp_list[$]
  );
    int n_segs;
    int seg_words;
    exp_list.delete();
    if (int'(stride) == 4 * int'(rwords)) begin
      n_segs    = 1;
      seg_words = int'(rows) * int'(rwords);
    end else begin
      n_segs    = int'(rows);
      seg_words = int'(rwords);
    end

    for (int s = 0; s < n_segs; s++) begin
      logic [31:0] a;
      int          rem;
      a   = base + 32'(s * int'(stride));
      rem = seg_words;
      while (rem > 0) begin
        int to_4k;
        int nb;
        burst_rec_t b;
        to_4k = 1024 - int'(a[11:2]);
        nb    = rem;
        if (MAX_BURST_BEATS < nb) nb = MAX_BURST_BEATS;
        if (to_4k < nb)           nb = to_4k;
        b.addr  = a;
        b.beats = nb;
        b.cycle = 0;
        exp_list.push_back(b);
        a   = a + (32'(nb) << 2);
        rem = rem - nb;
      end
    end
  endtask

  // ---------------------------------------------------------------------------
  // 2. Scoreboard trọn gói: Chạy lệnh & Đối chiếu Burst + Dữ liệu + Sentinel
  // ---------------------------------------------------------------------------
  task automatic verify_burst_list(
    input burst_rec_t exp_q[$],
    input burst_rec_t act_q[$],
    input string      tag,
    input string      ctx
  );
    int mism;
    mism = 0;
    if (act_q.size() != exp_q.size()) begin
      log_check(1'b0, tag, ctx,
                $sformatf("burst_count exp=%0d act=%0d", exp_q.size(), act_q.size()));
      return;
    end
    for (int i = 0; i < exp_q.size(); i++) begin
      if (act_q[i].addr !== exp_q[i].addr || act_q[i].beats != exp_q[i].beats) begin
        if (mism < 5) begin
          $display("  [MISMATCH %s burst %0d] exp=(0x%08x, %0d) act=(0x%08x, %0d)",
                   tag, i, exp_q[i].addr, exp_q[i].beats, act_q[i].addr, act_q[i].beats);
        end
        mism++;
      end
    end
    log_check(mism == 0, tag, ctx,
              $sformatf("bursts=%0d mismatches=%0d", exp_q.size(), mism));
  endtask

  task automatic run_rd_and_check(
    input logic [1:0]  dst,
    input logic [31:0] base,
    input logic [5:0]  rows,
    input logic [5:0]  rwords,
    input logic [15:0] stride,
    input logic        bank,
    input logic [31:0] data_seed,
    input string       tag
  );
    burst_rec_t exp_bursts[$];
    int         start_cyc, fin_cyc;
    bit         got_done, got_err;
    bit         wide;
    int         total_words;
    int         mism;
    string      ctx;

    ctx = $sformatf("dst=%0d base=0x%08x %0dx%0d st=%0d bk=%0d",
                    dst, base, rows, rwords, stride, bank);

    // Nạp dữ liệu mẫu duy nhất cho từng word kỳ vọng trong DRAM
    for (int r = 0; r < int'(rows); r++) begin
      for (int w = 0; w < int'(rwords); w++) begin
        logic [31:0] a, d;
        a = base + 32'(r * int'(stride)) + (32'(w) << 2);
        d = data_seed ^ (32'(r) << 16) ^ (32'(w) << 8) ^ (a >> 2);
        dram_write_word(a, d);
      end
    end

    clear_rd_logs();
    build_expected_bursts(base, rows, rwords, stride, exp_bursts);
    issue_rd_cmd(dst, base, rows, rwords, stride, bank, start_cyc);
    wait_rd_finish(got_done, got_err, fin_cyc);

    check_cond(got_done && !got_err, tag, ctx,
               $sformatf("done/err exp=1/0 act=%b/%b", got_done, got_err));
    verify_burst_list(exp_bursts, ar_log, {tag, ":AR"}, ctx);

    total_words = int'(rows) * int'(rwords);
    wide        = (dst == DST_BIAS);
    mism        = 0;

    if (dst == DST_DESC) begin
      check_eq_int(0, spm_wr_log.size(), {tag, ":NO_SPM"}, ctx, "spm_wr_cnt");
      check_eq_int(total_words, desc_log.size(), {tag, ":DESC_CNT"}, ctx, "desc_cnt");
      for (int i = 0; i < total_words && i < desc_log.size(); i++) begin
        logic [31:0] a, exp_d;
        a     = base + (32'(i) << 2);
        exp_d = dram_read_word(a);
        if (desc_log[i].idx !== 4'(i) || desc_log[i].data !== exp_d) begin
          if (mism < 5)
            $display("  [DESC MISMATCH %0d] exp=(idx=%0d,0x%08x) act=(idx=%0d,0x%08x)",
                     i, i, exp_d, desc_log[i].idx, desc_log[i].data);
          mism++;
        end
      end
      log_check(mism == 0, {tag, ":DESC_DATA"}, ctx,
                $sformatf("words=%0d mismatches=%0d", total_words, mism));
    end else begin
      check_eq_int(0, desc_log.size(), {tag, ":NO_DESC"}, ctx, "desc_cnt");
      check_eq_int(total_words, spm_wr_log.size(), {tag, ":SPM_CNT"}, ctx, "spm_wr_cnt");
      for (int n = 0; n < total_words && n < spm_wr_log.size(); n++) begin
        int          r, w;
        logic [31:0] a, exp_d;
        logic [9:0]  exp_sa;
        r      = n / int'(rwords);
        w      = n % int'(rwords);
        a      = base + 32'(r * int'(stride)) + (32'(w) << 2);
        exp_d  = dram_read_word(a);
        exp_sa = golden_spm_addr(r, w, wide);
        if (spm_wr_log[n].buf_id !== dst || spm_wr_log[n].bank !== bank ||
            spm_wr_log[n].addr !== exp_sa || spm_wr_log[n].data !== exp_d) begin
          if (mism < 5)
            $display("  [SPM_WR MISMATCH n=%0d] exp=(buf=%0d,bk=%0d,sa=%0d,0x%08x) act=(buf=%0d,bk=%0d,sa=%0d,0x%08x)",
                     n, dst, bank, exp_sa, exp_d,
                     spm_wr_log[n].buf_id, spm_wr_log[n].bank, spm_wr_log[n].addr, spm_wr_log[n].data);
          mism++;
        end
      end
      log_check(mism == 0, {tag, ":SPM_DATA"}, ctx,
                $sformatf("words=%0d mismatches=%0d", total_words, mism));
    end
  endtask

  task automatic run_wr_and_check(
    input logic        fmt,
    input logic [31:0] base,
    input logic [5:0]  rows,
    input logic [5:0]  rwords,
    input logic [15:0] stride,
    input logic        bank,
    input logic [31:0] data_seed,
    input string       tag
  );
    burst_rec_t  exp_bursts[$];
    int          start_cyc, fin_cyc;
    bit          got_done, got_err;
    bit          wide;
    int          total_words;
    int          mism;
    int          gap_mism;
    string       ctx;
    logic [31:0] sentinel;

    sentinel = 32'hDEAD_BEEF ^ data_seed;
    wide     = (fmt == FMT_INT32);
    ctx      = $sformatf("fmt=%0d base=0x%08x %0dx%0d st=%0d bk=%0d",
                         fmt, base, rows, rwords, stride, bank);

    // Nạp dữ liệu nguồn vào SPM C và đặt sentinel ở các khoảng hở (strided gaps) trên DRAM
    for (int r = 0; r < int'(rows); r++) begin
      for (int w = 0; w < int'(rwords); w++) begin
        logic [9:0]  sa;
        logic [31:0] a, d;
        sa = golden_spm_addr(r, w, wide);
        a  = base + 32'(r * int'(stride)) + (32'(w) << 2);
        d  = data_seed ^ (32'(r) << 16) ^ (32'(w) << 8) ^ {22'd0, sa};
        spm_c_write_word(bank, sa, d);
        dram_write_word(a, 32'h0000_0000);
      end
      if (int'(stride) > 4 * int'(rwords)) begin
        int gap_words;
        gap_words = (int'(stride) - 4 * int'(rwords)) / 4;
        if (gap_words <= 16) begin
          for (int g = 0; g < gap_words; g++) begin
            logic [31:0] ga;
            ga = base + 32'(r * int'(stride)) + (32'(int'(rwords) + g) << 2);
            dram_write_word(ga, sentinel ^ ga);
          end
        end else begin
          for (int g = 0; g < 4; g++) begin
            logic [31:0] ga1, ga2;
            ga1 = base + 32'(r * int'(stride)) + (32'(int'(rwords) + g) << 2);
            ga2 = base + 32'(r * int'(stride)) + (32'(int'(rwords) + gap_words - 4 + g) << 2);
            dram_write_word(ga1, sentinel ^ ga1);
            dram_write_word(ga2, sentinel ^ ga2);
          end
        end
      end
    end

    clear_wr_logs();
    build_expected_bursts(base, rows, rwords, stride, exp_bursts);
    issue_wr_cmd(fmt, base, rows, rwords, stride, bank, start_cyc);
    wait_wr_finish(got_done, got_err, fin_cyc);

    check_cond(got_done && !got_err, tag, ctx,
               $sformatf("done/err exp=1/0 act=%b/%b", got_done, got_err));
    verify_burst_list(exp_bursts, aw_log, {tag, ":AW"}, ctx);

    total_words = int'(rows) * int'(rwords);
    check_eq_int(total_words, spm_rd_log.size(), {tag, ":SPM_RD_CNT"}, ctx, "spm_rd_cnt");

    // Kiểm tra thứ tự đọc SPM C và dữ liệu ghi ra DRAM
    mism = 0;
    for (int n = 0; n < total_words; n++) begin
      int          r, w;
      logic [9:0]  exp_sa;
      logic [31:0] a, exp_d, act_d;
      r      = n / int'(rwords);
      w      = n % int'(rwords);
      exp_sa = golden_spm_addr(r, w, wide);
      a      = base + 32'(r * int'(stride)) + (32'(w) << 2);
      exp_d  = spm_c[bank][exp_sa];
      act_d  = dram_read_word(a);

      if (n < spm_rd_log.size()) begin
        if (spm_rd_log[n].bank !== bank || spm_rd_log[n].addr !== exp_sa) begin
          if (mism < 5)
            $display("  [SPM_RD MISMATCH n=%0d] exp=(bk=%0d,sa=%0d) act=(bk=%0d,sa=%0d)",
                     n, bank, exp_sa, spm_rd_log[n].bank, spm_rd_log[n].addr);
          mism++;
        end
      end
      if (act_d !== exp_d) begin
        if (mism < 5)
          $display("  [DRAM_WR MISMATCH n=%0d addr=0x%08x] exp=0x%08x act=0x%08x",
                   n, a, exp_d, act_d);
        mism++;
      end
    end
    log_check(mism == 0, {tag, ":WR_DATA"}, ctx,
              $sformatf("words=%0d mismatches=%0d", total_words, mism));

    // Kiểm tra khoảng hở strided trên DRAM không bị ghi đè
    if (int'(stride) > 4 * int'(rwords)) begin
      gap_mism = 0;
      for (int r = 0; r < int'(rows); r++) begin
        int gap_words;
        gap_words = (int'(stride) - 4 * int'(rwords)) / 4;
        if (gap_words <= 16) begin
          for (int g = 0; g < gap_words; g++) begin
            logic [31:0] ga, exp_g, act_g;
            ga    = base + 32'(r * int'(stride)) + (32'(int'(rwords) + g) << 2);
            exp_g = sentinel ^ ga;
            act_g = dram_read_word(ga);
            if (act_g !== exp_g) begin
              if (gap_mism < 5)
                $display("  [GAP CORRUPT addr=0x%08x] exp=0x%08x act=0x%08x", ga, exp_g, act_g);
              gap_mism++;
            end
          end
        end else begin
          for (int g = 0; g < 4; g++) begin
            logic [31:0] ga1, ga2, exp1, exp2, act1, act2;
            ga1  = base + 32'(r * int'(stride)) + (32'(int'(rwords) + g) << 2);
            ga2  = base + 32'(r * int'(stride)) + (32'(int'(rwords) + gap_words - 4 + g) << 2);
            exp1 = sentinel ^ ga1;
            act1 = dram_read_word(ga1);
            exp2 = sentinel ^ ga2;
            act2 = dram_read_word(ga2);
            if (act1 !== exp1) begin
              if (gap_mism < 5)
                $display("  [GAP CORRUPT addr=0x%08x] exp=0x%08x act=0x%08x", ga1, exp1, act1);
              gap_mism++;
            end
            if (act2 !== exp2) begin
              if (gap_mism < 5)
                $display("  [GAP CORRUPT addr=0x%08x] exp=0x%08x act=0x%08x", ga2, exp2, act2);
              gap_mism++;
            end
          end
        end
      end
      log_check(gap_mism == 0, {tag, ":GAP_SAFE"}, ctx,
                $sformatf("gap_mismatches=%0d", gap_mism));
    end
  endtask
