// Vplan TC_VPU_010: High-volume SV-seeded randomized stress test across modes,
// shifts, masks, extreme values, gaps, and mid-stream soft clears.
task automatic run_tc();
  vpu_cfg_t        cfg;
  logic [7:0]      masks [0:7];
  int              ic;

  apply_reset(3, 1'b1);
  masks = '{8'h01, 8'h03, 8'h07, 8'h0F, 8'h1F, 8'h3F, 8'h7F, 8'hFF};

  // 1. 40 random jobs covering all 4 modes, all 32 shifts, all 8 masks, wide & normal ranges
  for (int job = 0; job < 40; job++) begin
    int n_segs;
    cfg.post_en = (job % 4 != 0);
    cfg.relu_en = 1'(job % 2);
    case (job % 8)
      0: cfg.m0 = 32'h8000_0000;
      1: cfg.m0 = 32'h7FFF_FFFF;
      2: cfg.m0 = 32'h4000_0000;
      3: cfg.m0 = 32'hFFFF_FFFF;
      4: cfg.m0 = 32'd1717986918;
      5: cfg.m0 = 32'd0;
      default: cfg.m0 = prng_next();
    endcase
    cfg.sh = 5'(job % 32);

    clear_vpu_logs();
    bias_clear_all(BIAS_POISON);
    for (int j = 0; j < 32; j++) begin
      logic [31:0] bv;
      bv = ((prng_next() % 4) == 0) ? prng_next() : gen_val_from_seed(prng_next(), 0, j, 1'b0);
      bias_set(j, bv);
    end
    set_cfg(cfg);

    n_segs = 12 + int'(prng_next() % 20);
    for (int s = 0; s < n_segs; s++) begin
      logic [4:0]      r, col;
      logic [7:0]      m;
      logic [32*P-1:0] rdata;
      r   = 5'(prng_next() % 32);
      col = 5'((prng_next() % 4) * 8);
      m   = masks[prng_next() % 8];
      for (int c = 0; c < P; c++) begin
        int pick;
        pick = int'(prng_next() % 10);
        if      (pick == 0) rdata[32*c +: 32] = 32'h8000_0000;
        else if (pick == 1) rdata[32*c +: 32] = 32'h7FFF_FFFF;
        else if (pick == 2) rdata[32*c +: 32] = 32'd0;
        else if (pick == 3) rdata[32*c +: 32] = 32'hFFFF_FFFF;
        else if (pick < 6)  rdata[32*c +: 32] = prng_next();
        else                rdata[32*c +: 32] = gen_val_from_seed(prng_next(), s, c, 1'b0);
      end
      if ((prng_next() % 100) < 25)
        drive_idle_cycles(1 + int'(prng_next() % 4));
      drive_segment(r, col, m, rdata, ic);
    end

    finish_stream(1);
    check_segment_logs(cfg, $sformatf("STRESS_J%0d", job));

    // Xen kẽ i_soft_clr giữa luồng ở mỗi 10 job
    if ((job % 10) == 9) begin
      int pre;
      pre = 1 + int'(prng_next() % 5);
      clear_vpu_logs();
      for (int p = 0; p < pre; p++) begin
        logic [32*P-1:0] rdata;
        for (int c = 0; c < P; c++) rdata[32*c +: 32] = prng_next();
        drive_segment(5'(p), 5'd0, 8'hFF, rdata, ic, 1'b0);
      end
      pulse_soft_clr($sformatf("STRESS_SCLR_%0d", job), 1'(prng_next() & 1));
      drive_idle_cycles(LAT + 2);
    end
  end
endtask
