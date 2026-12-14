// =============================================================================
// env/vpu_tb_types.svh — Trạng thái TB, PRNG, Log/Check Helpers & Struct Giao dịch
// Được `include bên trong module tb_gemm_vpu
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
  bit    proto_chk_en = 1'b0;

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

  always @(posedge clk) begin
    cyc <= cyc + 1;
  end

  // ---------------------------------------------------------------------------
  // 2. Các hàm ghi log & kiểm tra (Check / Assertion Helpers)
  // ---------------------------------------------------------------------------
  task automatic log_check(
    input bit    pass,
    input string action,
    input string ctx,
    input string detail
  );
    checks++;
    if (!pass) errors++;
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
    bit ok;
    ok = (act === exp);
    log_check(ok, action, ctx, $sformatf("%s exp=0x%08x act=0x%08x", sig_name, exp, act));
  endtask

  task automatic check_eq_int(
    input int    exp,
    input int    act,
    input string action,
    input string ctx,
    input string sig_name
  );
    bit ok;
    ok = (act == exp);
    log_check(ok, action, ctx, $sformatf("%s exp=%0d act=%0d", sig_name, exp, act));
  endtask

  // ---------------------------------------------------------------------------
  // 3. Kiểu dữ liệu bản ghi giao dịch (Transaction Records)
  // ---------------------------------------------------------------------------
  typedef struct {
    logic              post_en;
    logic              relu_en;
    logic [31:0]       m0;
    logic [4:0]        sh;
  } vpu_cfg_t;

  typedef struct {
    logic [4:0]        row;
    logic [4:0]        col;
    logic [P-1:0]      mask;
    logic [32*P-1:0]   data;
    int                cycle;
  } vpu_in_rec_t;

  typedef struct {
    logic              fmt;
    logic [4:0]        row;
    logic [4:0]        col;
    logic [P-1:0]      mask;
    logic [32*P-1:0]   data;
    int                cycle;
  } vpu_wr_rec_t;

  typedef struct {
    logic [4:0]        col;
    int                cycle;
  } bias_rd_rec_t;
