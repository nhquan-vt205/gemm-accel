// Mọi testcase cấp top là dữ liệu: ảnh DRAM trước và sau, cộng danh sách tác vụ.
// Một dòng stim.txt = một lần START (xem model/gen/gen_accel_top_tc.py).
task automatic run_tc;
  int fd, fields, cnt, ign_bytes, soft_at, code;
  logic [31:0] ptr, err_addr, rd_err, wr_err, ign_a;
  load_hex({tc_dir, "/dram.hex"}, 0);
  load_hex({tc_dir, "/ref.hex"}, 1);
  fd = $fopen(stim_path, "r");
  if (fd == 0) $fatal(1, "TEST FAILED: cannot open %s", stim_path);
  while (!$feof(fd)) begin
    fields = $fscanf(fd, "%h %d %d %h %h %h %h %d %d",
                     ptr, cnt, code, err_addr, rd_err, wr_err, ign_a, ign_bytes, soft_at);
    if (fields <= 0) break;
    if (fields != 9) $fatal(1, "TEST FAILED: malformed task line");
    if (code < 0 || code > 4 || cnt < 0 || soft_at < 0)
      $fatal(1, "TEST FAILED: task line out of range");
    run_task(ptr, cnt, code, err_addr, rd_err, wr_err, ign_a, ign_bytes, soft_at);
  end
  $fclose(fd);
  if (task_num == 0) $fatal(1, "TEST FAILED: empty stimulus");
  check_dram();
endtask
