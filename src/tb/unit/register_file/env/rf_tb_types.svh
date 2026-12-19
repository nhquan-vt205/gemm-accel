// =============================================================================
// env/rf_tb_types.svh — Trạng thái TB, PRNG, Log/Check Helpers & Bản đồ thanh ghi theo spec
// Được `include bên trong module tb_gemm_register_file
// =============================================================================

  // ---------------------------------------------------------------------------
  // 1. Trạng thái toàn cục của TB, bộ đếm chu kỳ và PRNG
  // ---------------------------------------------------------------------------
  string tc_dir;
  string tc_id;
  int    seed   = 1;
  int    checks = 0;
  int    errors = 0;
  int    cyc    = 0;
  bit    proto_chk_en = 1'b0;     // bật checker black-box khi không reset
  bit    quiet        = 1'b0;     // 1: log_check chỉ in dòng FAIL (TC ngẫu nhiên dài)

  int unsigned rng_state = 32'h1357_9BDF;

  function automatic int unsigned prng_next();
    int unsigned x;
    x = (rng_state == 32'd0) ? 32'h9E37_79B9 : rng_state;
    x ^= (x << 13);
    x ^= (x >> 17);
    x ^= (x << 5);
    rng_state = x;
    return x;
  endfunction

  // Số ngẫu nhiên trong 0 .. n-1 (n > 0)
  function automatic int unsigned rnd(input int unsigned n);
    return prng_next() % n;
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
  end

  // ---------------------------------------------------------------------------
  // 2. Các hàm ghi log & kiểm tra (Check Helpers)
  //    [t = ...] [action] <ngữ cảnh/input> | <chi tiết exp/act> | PASS/FAIL
  // ---------------------------------------------------------------------------
  task automatic log_check(
    input bit    pass,
    input string action,
    input string ctx,
    input string detail
  );
    checks++;
    if (!pass) errors++;
    if (!pass || !quiet)
      $display("[t = %8s] [%-24s] %s | %s | %s",
               $sformatf("%0t", $time), action, ctx, detail,
               pass ? "PASS" : "FAIL");
  endtask

  task automatic check_cond(
    input bit    cond,
    input string action,
    input string ctx,
    input string detail
  );
    log_check(cond, action, ctx, detail);
  endtask

  task automatic check_eq32(
    input logic [31:0] exp,
    input logic [31:0] act,
    input string       action,
    input string       ctx,
    input string       sig_name
  );
    log_check(act === exp, action, ctx, $sformatf("%s exp=0x%08x act=0x%08x", sig_name, exp, act));
  endtask

  task automatic check_eq_int(
    input int    exp,
    input int    act,
    input string action,
    input string ctx,
    input string sig_name
  );
    log_check(act == exp, action, ctx, $sformatf("%s exp=%0d act=%0d", sig_name, exp, act));
  endtask

  // Lỗi của luật kiểm mỗi chu kỳ (chỉ gọi khi vi phạm)
  task automatic proto_fail(input string rule, input string msg);
    checks++;
    errors++;
    $display("[t = %8s] [%-24s] cyc=%0d | %s | FAIL",
             $sformatf("%0t", $time), rule, cyc, msg);
  endtask

  // ---------------------------------------------------------------------------
  // 3. Bản đồ thanh ghi (golden = bảng thanh ghi của spec)
  //    Cố ý viết số trực tiếp, không lấy từ gemm_pkg: TB độc lập với RTL, nên nếu gemm_pkg sai thì
  //    RTL và TB khác nhau và test báo lỗi.
  // ---------------------------------------------------------------------------
  localparam logic [31:0] BASE       = 32'h6000_0000;
  localparam logic [31:0] R_CTRL     = BASE + 32'h00;
  localparam logic [31:0] R_STATUS   = BASE + 32'h04;
  localparam logic [31:0] R_HW_CFG   = BASE + 32'h28;
  localparam logic [31:0] R_PERF_TOT = BASE + 32'h2C;
  localparam logic [31:0] R_PERF_LD  = BASE + 32'h30;
  localparam logic [31:0] R_PERF_CMP = BASE + 32'h34;
  localparam logic [31:0] R_PERF_ST  = BASE + 32'h38;
  localparam logic [31:0] R_DESC_PTR = BASE + 32'h40;
  localparam logic [31:0] R_ERR_ADDR = BASE + 32'h44;
  localparam logic [31:0] R_DONE_CNT = BASE + 32'h48;
  localparam logic [31:0] HW_CONFIG  = 32'h1100_2008;

  // STATUS = {24'b0, ERR_CODE[3:0], 1'b0, ERROR, BUSY, DONE}
  function automatic logic [31:0] st(input bit done, input bit busy, input bit err, input logic [3:0] code);
    return {24'd0, code, 1'b0, err, busy, done};
  endfunction
