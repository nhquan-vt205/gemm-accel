// =============================================================================
// env/dma_tb_types.svh — Trạng thái TB, PRNG, Log/Check Helpers & Struct Giao dịch
// Được `include bên trong module tb_gemm_dma_engine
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

  int unsigned rng_rd_state  = 32'h1234_5678;
  int unsigned rng_wr_state  = 32'h8765_4321;
  int unsigned rng_spm_state = 32'hCAFE_BABE;

  function automatic int unsigned prng_step(input int unsigned s);
    int unsigned x;
    x = (s == 32'd0) ? 32'h9E37_79B9 : s;
    x ^= (x << 13);
    x ^= (x >> 17);
    x ^= (x << 5);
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

  task automatic proto_fail(input string rule, input string msg);
    checks++;
    errors++;
    $display("[t = %8s] [%-24s] cyc=%0d | %s | FAIL",
             $sformatf("%0t", $time), rule, cyc, msg);
  endtask

  // ---------------------------------------------------------------------------
  // 3. Kiểu dữ liệu bản ghi giao dịch (Transaction Records)
  // ---------------------------------------------------------------------------
  typedef struct {
    logic [31:0] addr;
    int          beats;
    int          cycle;
  } burst_rec_t;

  typedef struct {
    logic [1:0]  buf_id;
    logic        bank;
    logic [9:0]  addr;
    logic [31:0] data;
    int          cycle;
  } spm_wr_rec_t;

  typedef struct {
    logic        bank;
    logic [9:0]  addr;
    int          cycle;
  } spm_rd_rec_t;

  typedef struct {
    logic [3:0]  idx;
    logic [31:0] data;
    int          cycle;
  } desc_rec_t;

  typedef struct {
    logic [31:0] addr;
    int          nb;
    int          beat;
    int          rlast_beat;
    int          burst_id;
    int          gap_left;
  } rd_req_t;
