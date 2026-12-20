// =============================================================================
// checker.svh — nạp ảnh DRAM, đọc chuỗi descriptor từ chính ảnh đó, so kết quả.
//
// Phép kiểm cuối bài là so từng byte giữa ảnh DRAM của DUT và ảnh tham chiếu do
// mô hình Python sinh (gemm_sched_model / gemm_golden): mọi sai số học, sai bank,
// sai địa chỉ hay sai định dạng C đều rơi vào đây. Vùng "ignore" chỉ dùng cho ca
// lỗi ghi, nơi một phần C của job hỏng đã nằm trong DRAM trước khi slave trả SLVERR.
// =============================================================================

int          ign_n;
logic [31:0] ign_addr [8];
int          ign_len  [8];

task automatic add_ignore(input logic [31:0] base, input int len);
  if (ign_n == 8) $fatal(1, "TEST FAILED: too many ignore regions");
  ign_addr[ign_n] = base;
  ign_len[ign_n]  = len;
  ign_n++;
endtask

function automatic bit ignored(input int a);
  for (int i = 0; i < ign_n; i++)
    if (a >= int'(ign_addr[i]) && a < int'(ign_addr[i]) + ign_len[i]) return 1;
  return 0;
endfunction

// which = 0: ảnh hiện tại của DRAM; 1: ảnh tham chiếu
task automatic load_hex(input string path, input int which);
  int fd, fields, n;
  logic [31:0] a;
  logic [7:0]  v;
  fd = $fopen(path, "r");
  if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", path);
  n = 0;
  while (!$feof(fd)) begin
    fields = $fscanf(fd, "%h %h", a, v);
    if (fields <= 0) break;
    if (fields != 2) $fatal(1, "TEST FAILED: malformed line in %s", path);
    if (which == 0) mem[int'(a)] = v;
    else ref_mem[int'(a)] = v;
    n++;
  end
  $fclose(fd);
  if (n == 0) $fatal(1, "TEST FAILED: empty image %s", path);
endtask

// ---- đọc chuỗi descriptor từ ảnh DRAM (chỉ để báo cáo số liệu) ---------------
function automatic int chain_len(input logic [31:0] ptr);
  logic [31:0] a;
  int n;
  if (ptr[5:0] != 0) return 0;
  a = ptr;
  n = 0;
  while (n < 64) begin
    n++;
    if (mem_rd32(a + 4 * 6) & 32'h1) break;   // LAST
    a = mem_rd32(a + 4 * 7);
    if (a[5:0] != 0) break;
  end
  return n;
endfunction

function automatic longint chain_macs(input logic [31:0] ptr);
  logic [31:0] a, dim;
  longint macs;
  int n;
  if (ptr[5:0] != 0) return 0;
  a = ptr;
  macs = 0;
  n = 0;
  while (n < 64) begin
    n++;
    dim = mem_rd32(a);
    macs += longint'(dim[7:0]) * longint'(dim[15:8]) * longint'(dim[23:16]);
    if (mem_rd32(a + 4 * 6) & 32'h1) break;
    a = mem_rd32(a + 4 * 7);
    if (a[5:0] != 0) break;
  end
  return macs;
endfunction

// ---- so ảnh DRAM -------------------------------------------------------------
task automatic check_dram;
  int a, bad, stray, checked;
  bad = 0;
  stray = 0;
  checked = 0;
  if (ref_mem.first(a))
    do begin
      if (!ignored(a)) begin
        checked++;
        if (!mem.exists(a) || mem[a] !== ref_mem[a]) begin
          bad++;
          if (bad <= 8)
            $display("[DIFF] addr=%08x expected=%02h got=%s", a, ref_mem[a],
                     mem.exists(a) ? $sformatf("%02h", mem[a]) : "none");
        end
      end
    end while (ref_mem.next(a));
  if (wrote.first(a))
    do begin
      if (!ref_mem.exists(a) && !ignored(a)) begin
        stray++;
        if (stray <= 8) $display("[STRAY] DUT wrote %08x = %02h", a, mem[a]);
      end
    end while (wrote.next(a));
  $display("[COV] tasks=%0d dram_bytes=%0d written=%0d rd_bursts=%0d wr_bursts=%0d rd_beats=%0d wr_beats=%0d",
           task_num, checked, wrote.num(), rd_bursts, wr_bursts, rd_beats_tot, wr_beats_tot);
  if (bad != 0 || stray != 0)
    $fatal(1, "TEST FAILED: DRAM mismatch (%0d bytes wrong, %0d bytes outside C)", bad, stray);
endtask
