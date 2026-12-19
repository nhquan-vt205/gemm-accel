// =============================================================================
// api/vpu_tb_scoreboard.svh — Golden Reference theo Spec & Scoreboard Kiểm tra
// Được `include bên trong module tb_gemm_vpu
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Công thức Golden trực tiếp từ Spec mục 1 (độc lập với 2-step của RTL)
  //    acc  = s32(c + bias)                         (wrap mod 2^32)
  //    prod = acc * M0                              (64-bit có dấu)
  //    y    = (prod + 2^(30 + sh)) >>> (31 + sh)    (65-bit có dấu, nửa lên)
  //    y    = relu_en ? max(y, 0) : y
  //    Y    = clamp(y, -128, 127)
  // ---------------------------------------------------------------------------
  function automatic logic signed [7:0] golden_post_lane(
    input logic signed [31:0] c_val,
    input logic signed [31:0] bias_val,
    input logic signed [31:0] m0_val,
    input logic [4:0]         sh_val,
    input logic               relu_en
  );
    logic signed [31:0] acc32;
    logic signed [63:0] acc_ext;
    logic signed [63:0] m0_ext;
    logic signed [63:0] prod64;
    logic signed [64:0] round_const;
    logic signed [64:0] sum65;
    logic signed [64:0] y65;
    int                 shift_amt;

    acc32       = c_val + bias_val;
    acc_ext     = $signed({{32{acc32[31]}}, acc32});
    m0_ext      = $signed({{32{m0_val[31]}}, m0_val});
    prod64      = acc_ext * m0_ext;
    round_const = 65'sd1 <<< (30 + int'(sh_val));
    sum65       = $signed({prod64[63], prod64}) + round_const;
    shift_amt   = 31 + int'(sh_val);
    y65         = sum65 >>> shift_amt;

    if (relu_en && (y65 < 65'sd0))
      y65 = 65'sd0;

    if (y65 > 65'sd127)
      return 8'sd127;
    else if (y65 < -65'sd128)
      return -8'sd128;
    else
      return $signed(y65[7:0]);
  endfunction

  // Hàm tạo dữ liệu xác định theo seed cho bài kiểm ma trận
  function automatic logic [31:0] gen_val_from_seed(
    input logic [31:0] dseed,
    input int          i,
    input int          j,
    input bit          wide_extreme = 1'b0
  );
    logic [31:0] h;
    h = dseed ^ (32'(i) * 32'h9E37_79B9) ^ (32'(j) * 32'h85EB_CA6B);
    h ^= (h >> 16);
    h *= 32'h7FEB_352D;
    h ^= (h >> 15);
    if (wide_extreme) begin
      return h;
    end else begin
      // Nằm trong miền hợp lệ |C| <= 2^19 với phân bố có dấu
      return {{12{h[19]}}, h[19:0]};
    end
  endfunction

  // ---------------------------------------------------------------------------
  // 2. Kiểm tra 1-1 giữa in_log, bias_rd_log và wr_log
  // ---------------------------------------------------------------------------
  task automatic check_segment_logs(
    input vpu_cfg_t cfg,
    input string    tag,
    input bit       verbose_pass = 1'b0
  );
    int n_in, n_wr, n_brd;
    int seg_errs;
    n_in     = in_log.size();
    n_wr     = wr_log.size();
    n_brd    = bias_rd_log.size();
    seg_errs = 0;

    check_eq_int(n_in, n_wr, {tag, ":wr_cnt"},
                 $sformatf("post=%0d relu=%0d sh=%0d", cfg.post_en, cfg.relu_en, cfg.sh),
                 "wr_log.size");
    check_eq_int(cfg.post_en ? n_in : 0, n_brd, {tag, ":bias_rd_cnt"},
                 $sformatf("post=%0d", cfg.post_en), "bias_rd_log.size");

    if (n_wr != n_in) return;

    for (int k = 0; k < n_in; k++) begin
      vpu_in_rec_t irec;
      vpu_wr_rec_t wrec;
      irec = in_log[k];
      wrec = wr_log[k];

      // Kiểm độ trễ chính xác LAT = 4 và metadata
      if ((wrec.cycle != irec.cycle + LAT) ||
          (wrec.fmt   !== cfg.post_en) ||
          (wrec.row   !== irec.row) ||
          (wrec.col   !== irec.col) ||
          (wrec.mask  !== irec.mask)) begin
        seg_errs++;
        log_check(1'b0, {tag, ":meta"},
                  $sformatf("seg=%0d in_cyc=%0d", k, irec.cycle),
                  $sformatf("exp=(cyc=%0d fmt=%b r=%0d c=%0d m=0x%02x) act=(cyc=%0d fmt=%b r=%0d c=%0d m=0x%02x)",
                            irec.cycle + LAT, cfg.post_en, irec.row, irec.col, irec.mask,
                            wrec.cycle, wrec.fmt, wrec.row, wrec.col, wrec.mask));
      end

      if (cfg.post_en) begin
        if (k < n_brd) begin
          if ((bias_rd_log[k].cycle != irec.cycle) || (bias_rd_log[k].col !== irec.col)) begin
            seg_errs++;
            log_check(1'b0, {tag, ":bias_rd"},
                      $sformatf("seg=%0d", k),
                      $sformatf("exp=(cyc=%0d col=%0d) act=(cyc=%0d col=%0d)",
                                irec.cycle, irec.col, bias_rd_log[k].cycle, bias_rd_log[k].col));
          end
        end

        // 192 bit cao phải bằng 0 khi fmt = 1
        if (wrec.data[32*P-1 : 8*P] !== '0) begin
          seg_errs++;
          log_check(1'b0, {tag, ":hi192"},
                    $sformatf("seg=%0d r=%0d c=%0d", k, irec.row, irec.col),
                    "o_c_wr_data[255:64] != 0");
        end

        // Kiểm từng lane có mask = 1
        for (int c = 0; c < P; c++) begin
          if (irec.mask[c]) begin
            int j;
            logic signed [31:0] cin_s, bias_s;
            logic signed [7:0]  exp_y, act_y;
            j      = int'(irec.col) + c;
            cin_s  = $signed(irec.data[32*c +: 32]);
            bias_s = $signed(bias_mem[j]);
            exp_y  = golden_post_lane(cin_s, bias_s, $signed(cfg.m0), cfg.sh, cfg.relu_en);
            act_y  = $signed(wrec.data[8*c +: 8]);
            if (act_y !== exp_y) begin
              seg_errs++;
              log_check(1'b0, {tag, ":lane_i8"},
                        $sformatf("seg=%0d (i=%0d,j=%0d) c=%0d bias=%0d m0=%0d sh=%0d relu=%0d",
                                  k, irec.row, j, cin_s, bias_s, $signed(cfg.m0), cfg.sh, cfg.relu_en),
                        $sformatf("Y exp=%0d(0x%02x) act=%0d(0x%02x)",
                                  exp_y, exp_y, act_y, act_y));
            end
          end
        end
      end else begin
        // POST_EN = 0: kiểm bypass INT32 cho từng lane có mask = 1
        for (int c = 0; c < P; c++) begin
          if (irec.mask[c]) begin
            logic [31:0] exp_w, act_w;
            exp_w = irec.data[32*c +: 32];
            act_w = wrec.data[32*c +: 32];
            if (act_w !== exp_w) begin
              seg_errs++;
              log_check(1'b0, {tag, ":lane_i32"},
                        $sformatf("seg=%0d (i=%0d,j=%0d)", k, irec.row, int'(irec.col) + c),
                        $sformatf("C exp=0x%08x act=0x%08x", exp_w, act_w));
            end
          end
        end
      end
    end

    if (seg_errs == 0) begin
      log_check(1'b1, {tag, ":segments"},
                $sformatf("n_seg=%0d post=%0d relu=%0d m0=0x%08x sh=%0d",
                          n_in, cfg.post_en, cfg.relu_en, cfg.m0, cfg.sh),
                "all segments bit-exact & LAT=4");
    end
  endtask

  // ---------------------------------------------------------------------------
  // 3. Kiểm tra toàn bộ Buffer C SRAM (1024 word): dữ liệu đúng, ghi đúng 1 lần,
  //    các ô ngoài (M, N) giữ nguyên C_SENTINEL
  // ---------------------------------------------------------------------------
  task automatic check_c_sram_matrix(
    input int         M,
    input int         N,
    input vpu_cfg_t   cfg,
    input logic [31:0] c_mat [0:31][0:31],
    input string      tag
  );
    int mat_errs;
    mat_errs = 0;

    if (!cfg.post_en) begin
      // INT32: mỗi phần tử (i, j) chiếm 1 word tại waddr = (i << 5) | j
      for (int i = 0; i < 32; i++) begin
        for (int j = 0; j < 32; j++) begin
          int waddr;
          waddr = (i << 5) | j;
          if (i < M && j < N) begin
            if ((c_sram[waddr] !== c_mat[i][j]) || (c_wr_word_cnt[waddr] != 1)) begin
              mat_errs++;
              if (mat_errs <= 8)
                log_check(1'b0, {tag, ":c_i32"},
                          $sformatf("(i=%0d,j=%0d)", i, j),
                          $sformatf("exp=0x%08x(cnt=1) act=0x%08x(cnt=%0d)",
                                    c_mat[i][j], c_sram[waddr], c_wr_word_cnt[waddr]));
            end
          end else begin
            if ((c_sram[waddr] !== C_SENTINEL) || (c_wr_word_cnt[waddr] != 0)) begin
              mat_errs++;
              if (mat_errs <= 8)
                log_check(1'b0, {tag, ":c_sent"},
                          $sformatf("(i=%0d,j=%0d)", i, j),
                          $sformatf("sentinel corrupted: act=0x%08x cnt=%0d",
                                    c_sram[waddr], c_wr_word_cnt[waddr]));
            end
          end
        end
      end
    end else begin
      // INT8: phần tử (i, j) chiếm byte (j & 3) của word (i << 5) | (j >> 2)
      for (int i = 0; i < 32; i++) begin
        for (int w = 0; w < 32; w++) begin
          int waddr;
          waddr = (i << 5) | w;
          for (int b = 0; b < 4; b++) begin
            int j;
            logic [7:0] exp_b, act_b;
            j     = (w << 2) | b;
            act_b = c_sram[waddr][8*b +: 8];
            if (i < M && j < N) begin
              exp_b = golden_post_lane($signed(c_mat[i][j]), $signed(bias_mem[j]),
                                       $signed(cfg.m0), cfg.sh, cfg.relu_en);
              if ((act_b !== exp_b) || (c_wr_byte_cnt[waddr][b] != 1)) begin
                mat_errs++;
                if (mat_errs <= 8)
                  log_check(1'b0, {tag, ":c_i8"},
                            $sformatf("(i=%0d,j=%0d)", i, j),
                            $sformatf("exp=0x%02x(cnt=1) act=0x%02x(cnt=%0d)",
                                      exp_b, act_b, c_wr_byte_cnt[waddr][b]));
              end
            end else begin
              logic [7:0] sent_b;
              sent_b = C_SENTINEL[8*b +: 8];
              if ((act_b !== sent_b) || (c_wr_byte_cnt[waddr][b] != 0)) begin
                mat_errs++;
                if (mat_errs <= 8)
                  log_check(1'b0, {tag, ":c_sent_b"},
                            $sformatf("(i=%0d,w=%0d,b=%0d)", i, w, b),
                            $sformatf("sentinel byte corrupted: exp=0x%02x act=0x%02x cnt=%0d",
                                      sent_b, act_b, c_wr_byte_cnt[waddr][b]));
              end
            end
          end
        end
      end
    end

    if (mat_errs == 0) begin
      log_check(1'b1, {tag, ":c_sram"},
                $sformatf("M=%0d N=%0d fmt=%0d", M, N, cfg.post_en),
                "all C SRAM cells & sentinels verified");
    end
  endtask

  // ---------------------------------------------------------------------------
  // 4. Chạy trọn vẹn 1 job ma trận M x N (kèm kiểm C SRAM & lịch timing)
  //    sched_mode:
  //      0 = back-to-back 0 gap (thông lượng đỉnh 1 đoạn/chu kỳ)
  //      1 = lịch xả chính xác của systolic array D_n(r) (kèm kiểm pe_done / AS-07)
  //      2 = khoảng trống ngẫu nhiên theo PRNG (+SEED)
  // ---------------------------------------------------------------------------
  task automatic run_matrix_job_and_check(
    input int          M,
    input int          N,
    input int          K,
    input vpu_cfg_t    cfg,
    input int          sched_mode,
    input logic [31:0] data_seed,
    input string       tag,
    input bit          wide_extreme = 1'b0
  );
    logic [31:0] c_mat [0:31][0:31];
    int          tm, tn, tile_i, tile_j, n_tile, stride_i;
    int          t0_cyc, cur_rel, target_rel, gap, issue_cyc, last_issue_cyc;

    c_sram_clear(C_SENTINEL);
    clear_vpu_logs();
    bias_clear_all(BIAS_POISON);

    for (int j = 0; j < N; j++) begin
      logic [31:0] bval;
      bval = gen_val_from_seed(data_seed ^ 32'hB1A5_0001, 0, j, wide_extreme);
      bias_set(j, bval);
    end
    for (int i = 0; i < M; i++) begin
      for (int j = 0; j < N; j++) begin
        c_mat[i][j] = gen_val_from_seed(data_seed, i, j, wide_extreme);
      end
    end

    set_cfg(cfg);
    tm       = (M + P - 1) / P;
    tn       = (N + P - 1) / P;
    stride_i = (K > P) ? K : P;

    // Căn chuẩn chu kỳ pe_start = 0 tại cạnh lên sau set_cfg; chu kỳ kế tiếp cần lái là cur_rel = 1
    @(posedge clk);
    t0_cyc         = cyc;
    cur_rel        = 1;
    n_tile         = 0;
    last_issue_cyc = 0;

    for (tile_i = 0; tile_i < tm; tile_i++) begin
      for (tile_j = 0; tile_j < tn; tile_j++) begin
        int i0, j0, nrows;
        logic [P-1:0] mask;
        i0    = tile_i * P;
        j0    = tile_j * P;
        nrows = ((M - i0) < P) ? (M - i0) : P;
        mask  = '0;
        for (int c = 0; c < P; c++) begin
          if ((j0 + c) < N) mask[c] = 1'b1;
        end

        for (int r = 0; r < nrows; r++) begin
          logic [32*P-1:0] row_vec;
          for (int c = 0; c < P; c++) begin
            if (mask[c])
              row_vec[32*c +: 32] = c_mat[i0 + r][j0 + c];
            else
              // Giá trị độc/ngẫu nhiên trên lane bị mask
              row_vec[32*c +: 32] = 32'h8000_0000 ^ prng_next();
          end

          if (sched_mode == 1) begin
            // D_n(r) = 1 + n*I + K + P + 1 + r (tính từ chu kỳ pe_start = 0)
            target_rel = 1 + n_tile * stride_i + K + P + 1 + r;
            if (target_rel > cur_rel) begin
              drive_idle_cycles(target_rel - cur_rel);
              cur_rel = target_rel;
            end
          end else if (sched_mode == 2) begin
            if ((prng_next() % 100) < 40) begin
              gap = 1 + int'(prng_next() % 4);
              drive_idle_cycles(gap);
              cur_rel += gap;
            end
          end

          drive_segment(5'(i0 + r), 5'(j0), mask, row_vec, issue_cyc);
          last_issue_cyc = issue_cyc;
          cur_rel++;
        end
        n_tile++;
      end
    end

    if (sched_mode == 1) begin
      int exp_pe_done_rel, r_last, nt_total;
      nt_total = tm * tn;
      r_last   = M - P * (tm - 1) - 1;
      exp_pe_done_rel = (nt_total - 1) * stride_i + K + P + r_last + LAT + 3;

      // Xả đúng LAT chu kỳ (kết thúc ở D_last + LAT), rồi kiểm tại D_last + LAT + 1 = pe_done
      drive_idle_cycles(LAT);
      // Tại cạnh sau LAT chu kỳ idle, o_c_wr_en của đoạn cuối vừa được lấy mẫu ở posedge cuối của drive_idle_cycles
      // Bây giờ đang ở chu kỳ D_last + LAT + 1 (tương ứng o_pe_done = 1)
      #1;
      check_cond(o_c_wr_en === 1'b0, {tag, ":pe_done_empty"},
                 $sformatf("M=%0d N=%0d K=%0d exp_cyc=%0d", M, N, K, exp_pe_done_rel),
                 $sformatf("o_c_wr_en at pe_done exp=0 act=%b", o_c_wr_en));
      check_eq_int(exp_pe_done_rel, (last_issue_cyc - t0_cyc) + LAT + 1,
                   {tag, ":compute_cyc"},
                   $sformatf("(%0d,%0d,%0d)", M, N, K), "COMPUTE_CYCLES");
      drive_idle_cycles(1);
    end else begin
      finish_stream(1);
    end

    check_segment_logs(cfg, tag);
    check_c_sram_matrix(M, N, cfg, c_mat, tag);
  endtask
