// TC_RF_015: R backpressure. rdata chốt ở cạnh bắt tay AR; rvalid/rdata giữ nguyên khi rready = 0 dù thanh ghi
// bên dưới bị ghi đè; arready = 0 trong lúc R treo; lần đọc sau thấy giá trị mới.
task automatic run_tc();
  string a;
  a = "r_stall";

  wr32(R_DESC_PTR, 32'h0BAD_F00D);

  send_ar(R_DESC_PTR, 0);
  repeat (3) begin
    check_eq32(1, {31'd0, s_axi_rvalid}, a, "rready=0", "rvalid");
    check_eq32(0, {31'd0, s_axi_arready}, a, "rready=0", "arready");
    check_eq32(32'h0BAD_F00D, s_axi_rdata, a, "rready=0", "rdata");
    tick();
  end

  // ghi đè đúng thanh ghi đang chờ đọc, trong lúc R còn treo
  wr32(R_DESC_PTR, 32'h1111_2222);
  check_eq32(1, {31'd0, s_axi_rvalid}, "r_stall_after_wr", "overwritten while R pending", "rvalid");
  check_eq32(32'h0BAD_F00D, s_axi_rdata, "r_stall_after_wr", "overwritten while R pending", "rdata");

  // nhận R: phải là giá trị cũ
  recv_r(0, 0);
  check_eq32(32'h0BAD_F00D, last_rdata, "r_old", "", "rdata");
  check_eq32(0, {30'd0, last_rresp}, "r_old", "", "rresp");

  // lần đọc kế thấy giá trị mới (có trễ AR và R)
  rd_is_dly("r_new", R_DESC_PTR, 32'h1111_2222, 1, 2, 0);
endtask
