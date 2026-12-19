// Giải mã w0..w10. Kiểm tra đủ 8 bit trước khi thu hẹp M,N,K về 6 bit.
module gemm_job_check (
  input logic [351:0] words,
  input logic reserved_bad,
  input logic [31:0] rd_idx, rd_addr,
  input logic [11:0] prev_kn,
  input logic nxt_a, nxt_b, nxt_bias, nxt_c, prev_b,
  output gemm_pkg::job_t decoded,
  output logic valid
);
  logic [31:0] dim, flags, shift, stride_c;
  logic [15:0] lda, ldb, ldc, bytes_a, bytes_b, bytes_c;
  assign dim = words[31:0];
  assign {ldb, lda} = words[159:128];
  assign stride_c = words[191:160];
  assign ldc = stride_c[15:0];
  assign flags = words[223:192];
  assign shift = words[351:320];
  assign bytes_a = {8'b0, dim[23:16]};
  assign bytes_b = {8'b0, dim[15:8]};
  assign bytes_c = flags[3] ? bytes_b : bytes_b << 2;

  function automatic logic stride_ok(input logic [15:0] raw, row_bytes);
    stride_ok = raw == 0 || (raw[1:0] == 0 && raw >= row_bytes);
  endfunction

  always_comb begin
    decoded.idx = rd_idx;
    decoded.daddr = rd_addr;
    decoded.m = dim[5:0];
    decoded.n = dim[13:8];
    decoded.k = dim[21:16];
    decoded.a = words[63:32];
    decoded.b = words[95:64];
    decoded.c = words[127:96];
    decoded.lda = lda == 0 ? bytes_a : lda;
    decoded.ldb = ldb == 0 ? bytes_b : ldb;
    decoded.ldc = ldc == 0 ? bytes_c : ldc;
    decoded.last = flags[0];
    decoded.waitp = flags[1];
    decoded.reuse = flags[2];
    decoded.post = flags[3];
    decoded.relu = flags[4];
    decoded.next = words[255:224];
    decoded.bias = words[287:256];
    decoded.qm0 = words[319:288];
    decoded.qsh = shift[4:0];
    decoded.ba = nxt_a;
    decoded.bb = flags[2] ? prev_b : nxt_b;
    decoded.bbias = flags[3] && nxt_bias;
    decoded.bc = nxt_c;
  end

  always_comb begin
    valid = dim[7:0] >= 1 && dim[7:0] <= 32 &&
            bytes_a >= 4 && bytes_a <= 32 && bytes_a[1:0] == 0 &&
            bytes_b >= 4 && bytes_b <= 32 && bytes_b[1:0] == 0 &&
            dim[31:24] == 0 && stride_c[31:16] == 0 &&
            flags[31:5] == 0 && shift[31:5] == 0 && !reserved_bad &&
            decoded.a[1:0] == 0 && decoded.c[1:0] == 0 &&
            (decoded.reuse || decoded.b[1:0] == 0) &&
            (!decoded.post || decoded.bias[1:0] == 0) &&
            stride_ok(lda, bytes_a) && stride_ok(ldb, bytes_b) && stride_ok(ldc, bytes_c) &&
            (!decoded.relu || decoded.post) &&
            (!decoded.reuse || (rd_idx != 0 && prev_kn == {decoded.k, decoded.n})) &&
            (decoded.last || decoded.next[5:0] == 0);
  end
endmodule
