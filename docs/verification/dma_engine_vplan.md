# Verification Plan — `gemm_dma_engine` (Spec-Driven, Black-Box)

## 1. Phạm vi, nguồn đặc tả và nguyên tắc khách quan

- **DUT**: `gemm_dma_engine` (tham số `MAX_BURST_BEATS`, mặc định 16, miền hợp lệ `1..256`; `localparam WFIFO_DEPTH = 4`).
- **Nguồn đặc tả duy nhất (không phụ thuộc RTL và không dẫn xuất vplan từ `model/gemm_dma_model.py`)**:
  - `docs/modules/dma_engine/latex/main.tex` (baseline v1.0)
  - `docs/system/latex/sections/s2_port_top.tex` (port AXI4-Full master & quy tắc không có đường tổ hợp AXI-in → AXI-out)
  - `docs/system/latex/sections/s5_luong_van_hanh.tex` (các pha DMA của descriptor, xử lý lỗi và chuỗi soft reset)
  - `docs/modules/local_sram/latex/main.tex` (giao tiếp cổng ghi A/B/BIAS và cổng đọc C độ trễ 1 chu kỳ)
  - `docs/modules/main_fsm/latex/main.tex` (giao tiếp lệnh DMA và cơ chế abort/soft_clr từ Main FSM)
  - `docs/decisions/latex/main.tex` (D-07, D-08, D-09, D-20, D-21, D-31, D-33, D-36)
- **Nguyên tắc phân tách kiểm chứng**:
  - Mọi hạng mục kiểm tra, corner case, assertion và lịch timing được rút trực tiếp từ đặc tả.
  - Golden model Python (`model/gemm_dma_model.py`) chỉ đóng vai trò công cụ tham chiếu độc lập ở tầng thuật toán; bộ vplan và generator không phụ thuộc vào các giả định riêng của model đó.
- **Ranh giới điều kiện hợp lệ (danh sách đóng theo mục 1 spec DMA)**:
  - **DMA bắt buộc kiểm và báo lỗi ngay ở `t+1` (`AS-10`)**: `rows == 0`, `rwords == 0`, `stride[1:0] != 2'b00`, `base[1:0] != 2'b00`.
  - **Main FSM / môi trường bảo đảm (DMA không kiểm, hành vi ngoài miền là không xác định)**: `rows <= 32`, `rwords <= 32`, `stride >= 4 * rwords`, `i_soft_clr` chỉ phát khi cả hai kênh đã rảnh, và SRAM thật giữ `i_spm_wr_ready = i_spm_rd_ready = 1` (tuy nhiên DMA vẫn phải tuân thủ `valid && ready` và công thức `m_axi_rready = RD_DATA && i_spm_wr_ready`).

---

## 2. Đánh giá khả năng dùng SVA trên Verilator 5.020 và QuestaSim

Đã kiểm nghiệm trực tiếp trên bản cài đặt hiện tại (**Verilator 5.020** với `--binary --timing --assert`):

| Cú pháp SystemVerilog Assertion | Verilator 5.020 | QuestaSim | Cách áp dụng trong môi trường DMA |
|---|---|---|---|
| Immediate `assert (cond) else ...` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng được trong procedural checker & task |
| Concurrent `assert property (@(posedge clk) disable iff (!rst_n) a \|-> b)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng trực tiếp cho mọi bất biến cùng chu kỳ (`AS-02`, `AS-03`, `AS-05` mutex, `AS-11`, biên SRAM) |
| Concurrent `assert property (@(posedge clk) disable iff (!rst_n) a \|=> b)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng trực tiếp cho quan hệ 1 chu kỳ (`AS-01`, `AS-06`, `AS-08`, `AS-10`, hạ `busy` sau `done`/`error`) |
| `$past(...)`, `$rose(...)`, `$fell(...)`, `$stable(...)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng cho `AS-01` (`$stable`), `AS-06` (`$rose`), `AS-05` |
| `cover property (@(posedge clk) disable iff (!rst_n) expr)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng thu thập functional coverage cho corner case & random |
| Action block `else $error(...)` / `else $fatal(...)` / `else task_call()` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng gọi task ghi nhận lỗi & in `TEST FAILED` |
| Gán trực tiếp biến module trong `else begin errs++; end` của `assert property` | **Lỗi nội bộ compiler** (`V3Localize.cpp:179`) | Hỗ trợ | **Tránh**: luôn gọi `task` hoặc `$error("TEST FAILED: ...")` trong nhánh `else` |
| Sequence delay `##1`, `##[m:n]`, `##[1:$]`, `throughout`, `until` | **Không hỗ trợ** (`%Error-UNSUPPORTED`) | Hỗ trợ đầy đủ | Quy đổi về thanh ghi phụ 1 chu kỳ + `\|->`/`\|=>` để chạy chung cả 2 simulator; bản sequence đa chu kỳ (nếu thêm) đặt trong `` `ifndef VERILATOR `` |

**Kết luận kiến trúc SVA**: Hoàn toàn có thể viết một module SVA black-box độc lập (ví dụ `dma_sva_checker.sv`, chỉ nối vào port ngoài của `gemm_dma_engine`) dùng `assert property` + `cover property` chuẩn, chạy được trên **cả Verilator 5.020 lẫn QuestaSim**.

---

## 3. Ma trận Assertion & Protocol Checker (SVA + Black-Box)

### 3.1. 11 Assertion bắt buộc trong Spec (`AS-01` .. `AS-11`)

| Mã | Yêu cầu từ Spec (mục 8) | Biểu diễn SVA khả chuyển (Verilator 5.020 + Questa) | Phạm vi quan sát | Vai trò debug |
|---|---|---|---|---|
| `AS-01` | Khi `valid && !ready` trên AR, AW, W thì chu kỳ sau `valid` vẫn bằng 1 và payload (`addr/len`, `wdata/wlast/wstrb`) không đổi | `(m_axi_arvalid && !m_axi_arready && !i_soft_clr) \|=> (m_axi_arvalid && $stable(m_axi_araddr) && $stable(m_axi_arlen))` (tương tự AW, W) | Black-box (port ngoài) | **SVA bắt tức thời** đúng chu kỳ vi phạm giao thức AXI |
| `AS-02` | `arvalid` / `awvalid` → `len < MAX_BURST_BEATS`, căn 4 byte (`addr[1:0] == 0`), và `addr[11:2] + len <= 1023` (không vượt biên 4 KiB) | `m_axi_arvalid \|-> (m_axi_arlen < MAX_BURST_BEATS) && (m_axi_araddr[1:0] == 2'b00) && ({1'b0, m_axi_araddr[11:2]} + {3'b0, m_axi_arlen} <= 11'd1023)` (tương tự AW) | Black-box | **SVA bắt tức thời** lỗi tính độ dài burst / tràn 4 KiB |
| `AS-03` | Không có AR mới khi burst đọc trước chưa có `rlast`; không có AW mới khi burst ghi trước chưa có B | Dùng cờ phụ `rd_outst` (lên khi AR hs, xuống khi RLAST hs) và `wr_outst` (lên khi AW hs, xuống khi B hs): `rd_outst \|-> !m_axi_arvalid`; `wr_outst \|-> !m_axi_awvalid` | Black-box | **SVA bắt tức thời** vi phạm giới hạn 1 burst outstanding |
| `AS-04` | Số beat W giữa hai lần `wlast` bằng `awlen + 1` của burst tương ứng (kể cả khi W đi trước AW) | Bộ đếm beat W + chốt `awlen` của burst hiện hành; khi cả AW và WLAST đã xong: `assert (w_cnt == awlen_lat + 1)`. Ngoài ra trên Questa có thể kèm sequence `` `ifndef VERILATOR `` | Black-box | **SVA / BFM bắt ngay** ở beat cuối burst; debug chi tiết bằng waveform khi W-before-AW |
| `AS-05` | `i_*_start && !o_*_busy` → đúng một `o_*_done` hoặc `o_*_error`; không đồng thời; `o_*_busy = 1` từ chu kỳ sau `start` đến hết chu kỳ `done`/`error` | (a) `!(o_rd_done && o_rd_error)`; (b) `(o_rd_done \|\| o_rd_error) \|-> o_rd_busy`; (c) `(o_rd_done \|\| o_rd_error) \|=> (!o_rd_busy && !o_rd_done && !o_rd_error)`; (d) `(i_rd_start && !o_rd_busy && !i_soft_clr) \|=> o_rd_busy`; (e) cờ `cmd_active` cấm xung `done`/`error` thứ 2 hoặc phát khi rảnh (tương tự WR) | Black-box | **SVA bắt tức thời** xung đôi, treo `busy`, hoặc `done`/`error` giả |
| `AS-06` | Sau khi `abort_seen = 1`, không có `arvalid` hay `awvalid` nào bật mới | Cờ phụ `rd_abort_lat` / `wr_abort_lat` (xóa khi start hoặc fin): `rd_abort_lat \|-> !$rose(m_axi_arvalid)`; `(wr_abort_lat && wr_bursts_started > 0) \|-> !$rose(m_axi_awvalid)` (và `wr_abort_d1 \|-> !$rose(m_axi_awvalid)`) | Black-box | **SVA bắt tức thời** burst lọt sau abort; kiểm biên `WR_NEXT` bằng waveform |
| `AS-07` | WFIFO không tràn, không pop khi rỗng | **Nội bộ DUT** (RTL tự giữ SVA nội bộ trên `u_wfifo`). Black-box kiểm gián tiếp: tổng `o_spm_rd_valid && i_spm_rd_ready` trừ tổng W handshake của burst hiện hành luôn trong `[0, WFIFO_DEPTH + 1]` (bao gồm 1 word đang trên đường đọc SRAM 1 chu kỳ) và dữ liệu W khớp 100% | Nội bộ RTL + Black-box gián tiếp | **SVA nội bộ + Black-box credit SVA** bắt ngay rò/tràn FIFO |
| `AS-08` | `i_soft_clr` → cả hai kênh về IDLE ở chu kỳ sau | `i_soft_clr \|=> (!o_rd_busy && !o_wr_busy && !m_axi_arvalid && !m_axi_awvalid && !m_axi_wvalid && !o_spm_wr_valid && !o_spm_rd_valid && !o_desc_valid && !o_rd_done && !o_rd_error && !o_wr_done && !o_wr_error)` | Black-box | **SVA bắt tức thời** tín hiệu không xóa sạch sau soft clear |
| `AS-09` | `o_spm_rd_valid` → `fifo_cnt + inflight < WFIFO_DEPTH` | **Nội bộ DUT** (RTL tự giữ SVA nội bộ). Black-box kiểm tương đương ở cổng ngoài: đếm `outstanding_spm_to_w` (tăng khi `o_spm_rd_valid && i_spm_rd_ready`, giảm khi `m_axi_wvalid && m_axi_wready`, xóa sau `WR_FIN`/reset) và kiểm `o_spm_rd_valid \|-> (outstanding_spm_to_w < WFIFO_DEPTH)` | Nội bộ RTL + Black-box tương đương | **SVA bắt tức thời** sai lệch credit D-08 |
| `AS-10` | Lệnh tham số không hợp lệ → `o_*_error` ở đúng chu kỳ ngay sau `start`, không có `arvalid`/`awvalid`/`wvalid`/`o_spm_*_valid`/`o_desc_valid` | `(i_rd_start && !o_rd_busy && !i_soft_clr && rd_params_inv) \|=> (o_rd_busy && o_rd_error && !o_rd_done && !m_axi_arvalid && !o_spm_wr_valid && !o_desc_valid)` (tương tự WR) | Black-box | **SVA bắt tức thời** lỗi bỏ sót kiểm tra tham số |
| `AS-11` | `m_axi_bready = 1`, `arsize = awsize = 3'b010`, `arburst = awburst = 2'b01`, `wstrb = 4'b1111` ở mọi chu kỳ | Kiểm cả khi `rst_n == 0` lẫn `rst_n == 1`: `assert property (@(posedge clk) (m_axi_bready === 1'b1) && (m_axi_arsize === 3'b010) && (m_axi_awsize === 3'b010) && (m_axi_arburst === 2'b01) && (m_axi_awburst === 2'b01) && (m_axi_wstrb === 4'b1111))` | Black-box | **SVA bắt tức thời** ở mọi chu kỳ |

### 3.2. Black-Box Interface Assertions bổ sung từ Spec (`BB-01` .. `BB-08`)

| Mã | Trích dẫn Spec | Biểu diễn SVA | Lý do cần thiết |
|---|---|---|---|
| `BB-01` | Mục 3: `o_spm_wr_buf` giá trị `3` không hợp lệ | `o_spm_wr_valid \|-> (o_spm_wr_buf != 2'd3)` | Bắt lỗi ghi nhầm descriptor vào SRAM |
| `BB-02` | Mục 3: `o_spm_wr_valid` (dst ≠ 3) và `o_desc_valid` (dst = 3) loại trừ nhau | `!(o_spm_wr_valid && o_desc_valid)` | Bắt lỗi giải mã `dst` |
| `BB-03` | Mục 3: miền địa chỉ SRAM A/B `0..255`, BIAS `0..31` | `o_spm_wr_valid \|-> ((o_spm_wr_buf == 2'd2) ? (o_spm_wr_addr < 10'd32) : (o_spm_wr_addr < 10'd256))` | Bắt lỗi tính địa chỉ `agen` tràn bank |
| `BB-04` | Mục 3 & 6: `m_axi_rready = (RD_DATA && i_spm_wr_ready)` | `(!i_spm_wr_ready) \|-> (!m_axi_rready && !o_spm_wr_valid && !o_desc_valid)`; `(!o_rd_busy) \|-> !m_axi_rready` | Xác nhận đúng công thức `rready` & không mở `rready` khi rảnh |
| `BB-05` | Mục 3: `o_spm_wr_valid` và `o_desc_valid` chỉ phát khi có bắt tay R (`m_axi_rvalid && m_axi_rready`) | `(o_spm_wr_valid \|\| o_desc_valid) \|-> (m_axi_rvalid && m_axi_rready)` | Bắt lỗi ghi SRAM giả khi không có beat R |
| `BB-06` | Mục 3: khi `o_spm_wr_valid` thì `o_spm_wr_data === m_axi_rdata`; khi `o_desc_valid` thì `o_desc_data === m_axi_rdata` | `o_spm_wr_valid \|-> (o_spm_wr_data === m_axi_rdata)`; `o_desc_valid \|-> (o_desc_data === m_axi_rdata)` | Xác nhận DMA không đảo byte hay biến đổi dữ liệu |
| `BB-07` | Mục 1 & 7: không phát `o_spm_rd_valid`, `m_axi_awvalid`, `m_axi_wvalid` khi kênh ghi rảnh; tương tự `m_axi_arvalid` khi kênh đọc rảnh | `(!o_wr_busy) \|-> (!o_spm_rd_valid && !m_axi_awvalid && !m_axi_wvalid)`; `(!o_rd_busy) \|-> !m_axi_arvalid` | Bắt rò rỉ tín hiệu điều khiển ở trạng thái IDLE |
| `BB-08` | Mục 3: `o_rd_busy` / `o_wr_busy` không có X/Z sau reset; các valid AXI/SPM không có X/Z sau reset | `!$isunknown({o_rd_busy, o_rd_done, o_rd_error, o_wr_busy, o_wr_done, o_wr_error, m_axi_arvalid, m_axi_rready, m_axi_awvalid, m_axi_wvalid, m_axi_bready, o_spm_wr_valid, o_spm_rd_valid, o_desc_valid})` | Bắt thiếu giá trị reset trên FF trạng thái (D-21) |

---

## 4. Phân tích sâu Corner Cases theo Spec & Phương pháp Debug

### Nhóm A — Chia đoạn, Cắt burst, Địa chỉ 2D & Biên 4 KiB (Mục 1, 2, 5, D-07, D-36)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `A1` | 3 ví dụ cắt burst trong mục 5 (`32×8` liên tục → `16×16`; `32×8` `lda=48` → `32×8`; `base=0x0FF8` 256w → `2 + 15×16 + 14`) | Kiểm khớp từng burst với đặc tả | Scoreboard AR/AW + `AS-02` | Log mismatch burst index |
| `A2` | Ranh giới liên tục vs có hở: `stride == 4*rwords` (1 đoạn gộp) vs `stride == 4*rwords + 4` (tách `rows` đoạn, hở đúng 1 word = 4 byte) | Bắt lỗi so sánh `stride == {rwords, 2'b00}` hoặc cộng lệch 1 word | Scoreboard AR/AW + Gap sentinel | Log + Waveform (`araddr`/`awaddr`, `arlen`/`awlen`) |
| `A3` | Sát biên 4 KiB: `base = ...0FFC` (1 beat tới biên), `...0FF8` (2 beat), `...0FC0` (16 beat vừa khít biên `0x1000` không cắt dư), và hàng strided cắt ngang biên 4 KiB giữa hàng | Bắt lỗi off-by-one `1024 - a[11:2]` (ví dụ dùng `1023 - a[11:2]` hoặc quên cộng khi `a[11:2] == 0`) | `AS-02` (SVA) + Scoreboard | **SVA báo ngay chu kỳ vi phạm** + Waveform xem `cur_addr`/`arlen` |
| `A4` | `stride` cực đại 16-bit không dấu (`16'hFFFC = 65532`) và `stride` có bit 15 = 1 (`16'h8000`) | Bắt lỗi mở rộng dấu (`signed`) khi cộng `seg_base + stride` (D-07) | Scoreboard AR/AW | Log địa chỉ sai (nhảy lùi thay vì tiến) |
| `A5` | Địa chỉ `base` vùng cao có bit 31 = 1 (`32'h8000_0000`, `32'hFFFF_F000`, `32'hFFFF_EFF8`) | Bắt lỗi so sánh có dấu hoặc cắt bit cao 32-bit | Scoreboard AR/AW + `AS-02` | Log địa chỉ |
| `A6` | Kích thước biên: nhỏ nhất `1×1` (1 word), 1 hàng rộng `1×32`, 32 hàng hẹp `32×1` (liên tục & strided), lớn nhất `32×32 = 1024` word (`seg_len = 1024`, cần đủ 11 bit `seg_left[10:0]`) | Bắt lỗi tràn bit ở bộ nhân `6×6` hoặc thanh ghi `seg_left`/`seg_len` 11-bit (`1024 = 11'h400`) | Scoreboard AR/AW/Data | Waveform xem `seg_left` bị cắt về 0 khi nạp 1024 |
| `A7` | Quét tham số `MAX_BURST_BEATS`: `1`, `2`, `4`, `15`, `16` (baseline), `17`, `256` (biên trên hợp lệ — đặc biệt `arlen = 8'hFF` không tràn `beats - 1`) | Bắt lỗi hằng cứng 16 hoặc tràn 8-bit khi `MAX_BURST_BEATS = 256` | `AS-02` (SVA) + Scoreboard | Log + Waveform kiểm `arlen`/`awlen = 255` |
| `A8` | Giá trị `MAX_BURST_BEATS` ngoài miền (`0`, `257`) | Spec mục 2 & 8: **phải bị chặn lúc elaboration** | Compile-time negative check | Log compile Verilator/Questa |

### Nhóm B — Ánh xạ Scratchpad, Descriptor & Chốt tham số (Mục 3, 4, 5, D-31)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `B1` | Đủ 4 đích đọc (`A=0`, `B=1`, `BIAS=2`, `FETCH=3`) và 2 format ghi (`INT32=0`, `INT8=1`), cả 2 bank `0` & `1` | Kiểm đúng `{r[4:0], w[2:0]}` (hẹp) vs `{r[4:0], w[4:0]}` (rộng) | Scoreboard SPM + `BB-01..03` | Log địa chỉ SPM sai |
| `B2` | Cách ly bank và vùng chưa ghi của SRAM + bảo toàn sentinel trong khoảng hở DRAM khi strided | Đảm bảo không ghi tràn sang bank kia hoặc vùng hở DRAM | Scoreboard sentinel | Log địa chỉ bị ghi đè |
| `B3` | Đảo toàn bộ tín hiệu lệnh (`dst/fmt`, `base`, `rows`, `rwords`, `stride`, `bank`) ngay sau chu kỳ `i_*_start = 1` | Spec mục 3: FSM được phép đổi ngay sau khi DMA chốt ở cạnh lên `start` | Scoreboard toàn bộ TC | Waveform kiểm tín hiệu chốt ở cạnh lên `start` |
| `B4` | `FETCH` với `MAX_BURST_BEATS < 16` (ví dụ 4 hoặc 1) | D-31: vẫn cắt thành nhiều burst, vẫn trả đủ 16 word qua `o_desc_valid`, `o_desc_idx = 0..15` liên tục, `o_spm_wr_valid = 0` | Scoreboard + `BB-01..02` | Waveform xem `o_desc_idx` qua ranh giới burst |

### Nhóm C — Timing chính xác theo chu kỳ & Thông lượng (Hình 6-1, Hình 7-1, Mục 6, 7, 8)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `C1` | Hình 6-1 (đọc 4 beat, `arready` trễ 1, gap R = 1): `arvalid` ở `t+1`, AR hs `t+2`, 4 beat R & `o_spm_wr_valid` ở `t+4..t+7`, `o_rd_done` ở `t+8`, `o_rd_busy = 1` suốt `t+1..t+8` | Kiểm chính xác từng chu kỳ FSM kênh đọc | Timing check trong TC | **Waveform (FST/WLF)**: đối chiếu trực tiếp với Hình 6-1 |
| `C2` | Hình 7-1 (ghi 4 beat, `awready` trễ 1, `wready=1`, `bvalid` ở `t+8`): `awvalid` & lần đọc SRAM đầu ở `t+2`, beat W đầu ở `t+4`, `wlast` ở `t+7`, `bvalid` ở `t+8`, `o_wr_done` ở `t+10`, `o_wr_busy = 1` suốt `t+1..t+10` | Kiểm chính xác đường ống `WR_NEXT → WR_BURST → WFIFO → W → WR_RESP → WR_NEXT → WR_FIN` | Timing check trong TC | **Waveform (FST/WLF)**: đối chiếu trực tiếp với Hình 7-1 |
| `C3` | Thông lượng duy trì 1 beat/chu kỳ trên burst dài (16 beat, 0 stall) và khoảng cách giữa 2 burst liên tiếp (`RD`: đúng 1 chu kỳ `RD_ADDR` + độ trễ slave; `WR`: đúng 1 chu kỳ `WR_NEXT` sau `B`) | Phát hiện bọt ẩn làm giảm băng thông (D-25) | Timing check trong TC | **Waveform**: soi khoảng trống giữa các beat và giữa 2 burst |
| `C4` | Back-to-back 0 chu kỳ trống: phát `i_*_start` mới ngay ở chu kỳ đầu tiên `o_*_busy == 0` sau `done` và sau `error` | Bắt lỗi cờ/bộ đếm (`err`, `abort_seen`, `agen`, `wfifo`) chưa sạch kịp cho lệnh kế tiếp | `AS-05` (SVA) + Scoreboard | **Waveform**: soi biên chuyển `FIN → IDLE → lệnh mới` |
| `C5` | Không có đường tổ hợp `m_axi_*` vào → `m_axi_*` ra (mục 3 spec DMA & mục 1.7 spec hệ thống) | Đảm bảo đầu ra AXI lấy từ thanh ghi (trừ `m_axi_rready` từ `i_spm_wr_ready`) | Kiểm tra cấu trúc/timing trên `arvalid`/`awvalid`/`wvalid`/`rready` | **Waveform**: xác nhận chuyển trạng thái AXI-out luôn sau cạnh lên clock, không giật cùng thời điểm AXI-in đổi |

### Nhóm D — Giao thức AXI4, Backpressure & WFIFO Credit (Mục 3, 6, 7, D-08)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `D1` | Stall dài trên `arready`, `awready`, `wready` (1..20 chu kỳ) | Kiểm `AS-01` giữ ổn định toàn bộ payload khi bị giữ | `AS-01` (SVA) | **SVA báo chính xác chu kỳ đổi payload** |
| `D2` | Đủ 3 thứ tự tương đối giữa `AW` và `WLAST`: (i) `AW` xong trước `WLAST`; (ii) `AW` và `WLAST` bắt tay **cùng một chu kỳ**; (iii) `WLAST` xong **trước `AW`** nhiều chu kỳ (`aw_delay = 20, w_delay = 0`) | Spec mục 7: `wvalid` không chờ `awready`, `WR_BURST → WR_RESP` chỉ khi cả AW xong VÀ `w_left == 0` | `AS-03`, `AS-04` (SVA) + Scoreboard | **Waveform**: soi `awvalid/awready`, `wvalid/wlast`, `bvalid` và thời điểm chuyển `WR_RESP` |
| `D3` | Stall `wready` kéo dài để đẩy WFIFO đầy đúng ngưỡng `WFIFO_DEPTH = 4` (`fifo_cnt + inflight == 4`), rồi nhả `wready` liên tục | Kiểm credit D-08 (`AS-07`, `AS-09`), không đọc thừa SRAM, không mất/lặp beat | `AS-07`, `AS-09` (SVA) + Scoreboard | **Waveform**: soi `o_spm_rd_valid`, `i_spm_rd_rvalid`, `m_axi_wvalid/wready`, `fifo_cnt`, `inflight` |
| `D4` | `wvalid` rơi về 0 giữa 2 beat khi FIFO cạn tạm thời? (hoặc kiểm không phát `wvalid` sớm trước `t+4`, không phát beat dư sau `wlast`) | Xác nhận WFIFO head hợp lệ đúng lúc, không underflow | `AS-01`, `AS-04`, `AS-07` (SVA) | **Waveform** |
| `D5` | Bubble ngẫu nhiên trên `rvalid` và trễ dài trên `bvalid` giữa nhiều burst | Kiểm `AS-03` (không phát AW mới trước B) và không lặp ghi SRAM khi `rvalid=0` | `AS-03`, `BB-05` (SVA) + Scoreboard | **SVA** + Log |
| `D6` | Backpressure trên `i_spm_wr_ready` (`0`/`1` ngẫu nhiên) cho cả `LOAD_A` và `FETCH` | Spec mục 3 & 6: `m_axi_rready = RD_DATA && i_spm_wr_ready` cho mọi `dst` kể cả `dst=3` | `BB-04`, `BB-05` (SVA) + Scoreboard | **SVA** + **Waveform** soi `i_spm_wr_ready` ↔ `m_axi_rready` ↔ `o_spm_wr_valid`/`o_desc_valid` |

### Nhóm E — Tham số không hợp lệ & Bỏ qua lệnh khi bận (Mục 1, 3, 6, 7, `AS-10`)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `E1` | Từng điều kiện sai riêng lẻ và kết hợp trên cả RD & WR: `rows=0`, `rwords=0`, `stride[1:0] ∈ {1,2,3}`, `base[1:0] ∈ {1,2,3}` (trên mọi `dst`/`fmt`) | Đúng `t+1`: `o_*_busy=1`, `o_*_error=1`, `o_*_done=0`; đúng `t+2`: về `0`; 0 giao dịch AXI/SPM/DESC | `AS-10`, `AS-05` (SVA) | **SVA bắt tức thời** |
| `E2` | Phát `i_rd_start` / `i_wr_start` (với tham số hợp lệ hoặc không hợp lệ) khi kênh đang bận ở từng trạng thái (`RD_ADDR`, `RD_DATA`, `WR_NEXT`, `WR_BURST`, `WR_RESP`) | Phải bị bỏ qua hoàn toàn, không làm hỏng lệnh đang chạy | Scoreboard + `AS-05` | Log + Waveform |
| `E3` | Phát `i_rd_start` / `i_wr_start` ở **đúng chu kỳ `o_*_done = 1` hoặc `o_*_error = 1`** | Spec mục 3: `o_*_busy = 1` cho đến **hết chu kỳ báo done/error**; không nhận lệnh mới trong khoảng này → phải bị bỏ qua! | `AS-05` (SVA) + kiểm không có AR/AW mới phát sinh | **Waveform**: soi cạnh lên của chu kỳ `FIN` khi `start=1` và `busy=1` |

### Nhóm F — Xử lý lỗi AXI (Mục 1, 6, 7, 8)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `F1` | `rresp ∈ {EXOKAY(1), SLVERR(2), DECERR(3)}` ở: (i) beat đầu burst 0; (ii) beat giữa burst 0; (iii) **beat cuối của burst cuối** | Mọi mã khác `OKAY(0)` đều lỗi; beat lỗi **vẫn được ghi vào SRAM**; burst chạy tới `rlast`; không phát AR mới; báo `o_rd_error=1` (kể cả khi lỗi xảy ra ở đúng beat cuối cùng) | Scoreboard + `AS-05` | Log + Waveform kiểm `err` chốt kịp trước khi chuyển `RD_FIN` |
| `F2` | `rlast` sớm (`got < exp`): ở beat 0 của burst ≥ 2 beat, và ở beat giữa của burst nhiều beat (trong lệnh đa burst) | Burst kết thúc ngay ở beat `rlast`, chỉ các beat `got <= exp` được ghi, không AR mới, `o_rd_error=1` | Scoreboard + `AS-03`, `AS-05` | **Waveform**: soi `got`, `exp`, `rlast`, chuyển trạng thái về `RD_FIN` |
| `F3` | `rlast` trễ (`got == exp && !rlast`) rồi thêm `1..5` beat dư trên: (i) **burst 1 beat (`exp = 1`)**; (ii) burst nhiều beat vào SRAM; (iii) burst `FETCH` (`dst = 3`) | DMA giữ `rready = 1`, nuốt hết beat dư **nhưng không ghi SRAM / không phát `o_desc_valid` / không tăng `agen`**, dừng ở beat có `rlast = 1`, không AR mới, `o_rd_error = 1` | Scoreboard (`spm_wr_cnt`/`desc_cnt`, không ghi đè địa chỉ kế) + `AS-05` | **Waveform**: soi cửa sổ beat dư (`got > exp`): `rvalid && rready == 1` trong khi `o_spm_wr_valid == 0` và `o_desc_valid == 0` |
| `F4` | Lỗi kép: `rresp != OKAY` kết hợp `rlast` sớm hoặc `rlast` trễ trong cùng một burst | Không treo FSM, kết thúc đúng 1 xung `o_rd_error = 1`, phục hồi sạch ở lệnh sau | `AS-05` + Scoreboard | Waveform |
| `F5` | `bresp ∈ {EXOKAY(1), SLVERR(2), DECERR(3)}` ở: (i) burst 0; (ii) burst giữa; (iii) **burst cuối cùng** của lệnh ghi | Không phát AW/W mới sau burst lỗi, báo `o_wr_error = 1`, xóa WFIFO; lệnh ghi sạch ngay sau đó không bị dữ liệu tồn đọng từ WFIFO | Scoreboard + `AS-05` | Log + Waveform kiểm `i_clr` ở `WR_FIN` |

### Nhóm G — Abort, Reset bất đồng bộ & Soft Clear (Mục 1, 3, 6, 7, 8, D-21, D-33)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `G1` | RD abort (giữ mức & **xung 1 chu kỳ**) ở: (i) `RD_ADDR` đang stall `arready`; (ii) `RD_DATA` giữa burst 0; (iii) **đúng chu kỳ `rlast`** của burst 0 (còn burst 1 chưa phát) | Cờ `abort_seen` được chốt dù xung chỉ dài 1 chu kỳ; burst đang cam kết chạy hết; không phát AR mới (`AS-06`); kết thúc bằng **`o_rd_done = 1`** (không phải error) | `AS-06`, `AS-05` (SVA) + Scoreboard | **Waveform**: đặc biệt trường hợp (iii) — kiểm abort ở đúng chu kỳ `rlast` có chặn được burst 1 hay không |
| `G2` | WR abort (giữ mức & **xung 1 chu kỳ**) ở: (i) `WR_NEXT` (chu kỳ `t+1` trước khi vào `WR_BURST`); (ii) `WR_BURST` trước/sau `awready`; (iii) `WR_RESP` đang chờ `bvalid`; (iv) **đúng chu kỳ `bvalid`** trước khi quay lại `WR_NEXT` | Burst đã vào `WR_BURST` hoàn tất đủ beat W & B; không phát AW mới sau khi `abort_seen` chốt (`AS-06`); kết thúc bằng **`o_wr_done = 1`**; xóa WFIFO | `AS-06`, `AS-05` (SVA) + Scoreboard | **Waveform**: soi biên `WR_NEXT`/`WR_BURST`/`WR_RESP` |
| `G3` | Abort + lỗi AXI (`rresp`/`rlast`/`bresp`) trong cùng lệnh | Lỗi luôn ưu tiên → kết thúc bằng **`o_*_error = 1`** (không bị abort che mất lỗi) | `AS-05` + Scoreboard | Log |
| `G4` | `i_*_abort = 1` trong lúc `IDLE` (kể cả trùng chu kỳ `i_*_start = 1`, rồi hạ về 0 ở `t+1`) | Bảng 6-1 & 7-1: tại `IDLE` khi nhận `start`, `abort_seen <= 0` → không được mang cờ abort cũ sang lệnh mới | Scoreboard (đủ mọi burst) | **Waveform**: soi `abort_seen` ở `t` và `t+1` |
| `G5` | `rst_n = 0` bất đồng bộ (kiểm trước cạnh lên kế tiếp) trong khi: AR stalled, R đang truyền, AW/W đang truyền với WFIFO đầy, chờ B | Mọi output điều khiển về 0 tức thì trước posedge (`m_axi_bready` giữ 1, `AS-11` giữ đúng); sau nhả reset chạy lệnh mới hoàn toàn sạch | `AS-11` + Reset checker | **Waveform** (kiểm thời điểm async trước cạnh clock) |
| `G6` | `i_soft_clr` (1 chu kỳ khi rảnh) sau reset, sau lệnh OK, sau lệnh ERROR và sau lệnh ABORT | `AS-08`: chu kỳ sau cả hai kênh ở IDLE, không tạo `done`/`error`, lệnh kế tiếp chạy sạch | `AS-08` (SVA) + Scoreboard | **SVA** |

### Nhóm H — Song song toàn phần (Full-Duplex) & Chuỗi pha thực tế (Mục 1, 4, Spec hệ thống mục 4)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `H1` | RD và WR cùng vượt biên 4 KiB đồng thời dưới hồ sơ stall bất đối xứng (RD nhanh / WR chậm và ngược lại) | Xác nhận 2 kênh và 2 instance `u_agen_rd`/`u_agen_wr` hoàn toàn độc lập | Toàn bộ SVA + Scoreboard 2 kênh | Waveform kiểm chéo 2 kênh |
| `H2` | Mô phỏng pipeline nhiều descriptor như Main FSM: `FETCH → LOAD_BIAS → LOAD_A → LOAD_B` chạy nối tiếp trên kênh đọc chồng lên `STORE_C` (INT32 rồi INT8) trên kênh ghi | Phản ánh đúng lưu lượng hệ thống thực tế | Toàn bộ SVA + Scoreboard | Waveform |
| `H3` | Cách ly lỗi & abort giữa hai kênh: (i) RD lỗi `rresp`/`rlast` trong khi WR chạy xong `done` và đúng dữ liệu; (ii) WR lỗi `bresp` trong khi RD chạy xong `done`; (iii) abort một kênh trong khi kênh kia chạy bình thường | Không rò trạng thái `err`/`abort_seen` giữa `u_rd` và `u_wr` | `AS-05`, `AS-06` + Scoreboard | Log + Waveform |

---

## 5. Kế hoạch Kiểm thử Random có Ràng buộc (Constrained-Random Plan)

### 5.1. Hai trục seed độc lập
- **Data seed (`--seed` trong `model/gen/gen_dma_engine_tc.py`)**: quyết định chuỗi lệnh trong `stim.txt` (loại lệnh, địa chỉ, kích thước, stride, loại lỗi/abort, dữ liệu mẫu) — lưu kèm `meta.json` để tái hiện 100%.
- **Simulation seed (`SEED` trong `make sim` / `SEEDS` trong `make regress`)**: quyết định lịch stall AXI (`arready`, `rvalid` bubbles, `awready`, `wready`, `bvalid` latency) và backpressure `i_spm_wr_ready` ở runtime.
- Một tập vector data seed chạy qua nhiều simulation seed (`SEEDS=1,7,13`) sẽ khám phá các tổ hợp thời điểm khác nhau của cùng kịch bản (ví dụ abort rơi vào `RD_ADDR` ở seed 1, rơi vào `RD_DATA` ở seed 7, rơi sát `rlast` ở seed 13).

### 5.2. Phân bố & Ràng buộc ép biên (Corner-Biased Randomization)

Không dùng phân bố đều thuần túy (vì xác suất rơi đúng biên 4 KiB chỉ ~1/1024). Generator phải áp dụng phân bố có trọng số theo spec:

| Thuộc tính | Ràng buộc hợp lệ theo Spec | Phân bố trọng số ép góc cạnh |
|---|---|---|
| **Loại thao tác** | RD, WR, CONC, RD_ERR, WR_ERR, RD_ABT, WR_ABT, INV, B2B, SOFT_CLR | `RD` 24%, `WR` 24%, `CONC` 18%, `RD_ERR` 8%, `WR_ERR` 8%, `RD_ABT` 6%, `WR_ABT` 6%, `INV` 4%, `SOFT_CLR` 2% |
| **Địa chỉ `base`** | `base[1:0] == 2'b00` (riêng `FETCH`: `base[5:0] == 6'b0` khi test thường) | 30% sát biên 4 KiB (`page - 4*k`, `k ∈ 1..16`), 10% vùng cao `bit[31]=1` (`0x8000_0000+`), 60% ngẫu nhiên căn 4 byte (khi `CONC`: tách 2 vùng địa chỉ RD/WR không trùng nhau) |
| **Kích thước (`rows`, `rwords`)** | `rows ∈ 1..32`; `rwords ∈ 1..8` (A/B/C8), `1..32` (BIAS/C32), `1×16` (FETCH) | 30% chọn từ tập biên `{1, 2, 7, 8, 15, 16, 31, 32}`, 70% đều trong miền hợp lệ |
| **`stride`** | Bội của 4, `>= 4*rwords`, `< 65536` | 45% liên tục (`4*rwords`), 20% hở tối thiểu (`4*rwords + 4`), 25% hở vừa (`+ 8..64`), 10% hở lớn (`16'h8000..16'hFFFC`) |
| **Hồ sơ stall AXI** | Tuân thủ giao thức AXI4 | Xoay vòng 5 profile: `0` (0-stall 1 beat/cyc), `1` (cân bằng 60/70%), `2` (stall nặng 30/40%), `3` (W-before-AW: AW 15% / W 90%), `4` (WFIFO-full: AW 90% / W 20%) |
| **Lỗi đọc (`RD_ERR`)** | `rresp ∈ {1,2,3}`, `rlast` sớm (`0..nb-2`), `rlast` trễ (`nb..nb+4`) | Chọn ngẫu nhiên `bidx` gồm cả burst đầu (`0`), burst giữa và burst cuối (`len-1`); gồm cả beat đầu (`0`) và beat cuối (`nb-1`) |
| **Lỗi ghi (`WR_ERR`)** | `bresp ∈ {1,2,3}` | Gồm cả burst đầu (`0`), burst giữa và burst cuối (`len-1`) |
| **Abort (`RD_ABT`, `WR_ABT`)** | Giữ mức hoặc xung 1 chu kỳ | Thời điểm `ab_cyc` quét từ `1` chu kỳ đến cuối lệnh; trộn 50% giữ mức / 50% xung 1 chu kỳ |

### 5.3. Mục tiêu Functional Coverage (`cover property` / TB bins)

Bộ random regression + directed regression cần đạt 100% hit ở các bin sau:
- `COV_DST`: đủ 4 giá trị `i_rd_dst` (`0, 1, 2, 3`) × 2 bank (`0, 1`).
- `COV_FMT`: đủ 2 giá trị `i_wr_fmt` (`0, 1`) × 2 bank (`0, 1`).
- `COV_4K_SPLIT`: có cả AR và AW cắt burst do biên 4 KiB (`addr[11:2] + arlen == 1023` với `arlen + 1 < MAX_BURST_BEATS`).
- `COV_STRIDE_MODE`: có cả liên tục (`stride == 4*rwords`), hở 1 word (`+4`), và `stride[15] == 1`.
- `COV_AW_W_ORDER`: hit đủ 3 bin — `AW` trước `WLAST`, `AW` cùng chu kỳ `WLAST`, `WLAST` trước `AW`.
- `COV_WFIFO_FULL`: `outstanding_spm_to_w == WFIFO_DEPTH` (WFIFO chạm đầy khi `m_axi_wready == 0`).
- `COV_AXI_STALL`: hit `valid && !ready` trên đủ cả AR, AW, W và `rvalid && !rready` (khi `i_spm_wr_ready == 0`).
- `COV_ERR_TYPES`: hit đủ `rresp = 1,2,3`, `rlast` sớm, `rlast` trễ, `bresp = 1,2,3`, và 4 loại tham số sai trên cả 2 kênh.
- `COV_ABORT_OUTCOME`: hit đủ `abort → done` và `abort + err → error` trên cả 2 kênh.
- `COV_CONCURRENT`: `o_rd_busy && o_wr_busy` đồng thời và `m_axi_rvalid && m_axi_wvalid` trong cùng chu kỳ.

---

## 6. Chiến lược Debug: SVA vs Waveform (FST/WLF)

| Loại lỗi / Hiện tượng | Công cụ debug ưu tiên | Lý do & Bộ tín hiệu cần mở khi xem Waveform |
|---|---|---|
| Vi phạm ổn định AXI (`AS-01`), vượt 4 KiB (`AS-02`), vượt 1 burst outstanding (`AS-03`), sai hằng số (`AS-11`), xung `done`/`error` bất thường (`AS-05`), phát AR/AW sau abort (`AS-06`), sai `AS-08`/`AS-10`, sai biên SRAM (`BB-01..08`) | **SVA (`dma_sva_checker.sv`)** | SVA dừng/báo lỗi tại **đúng chu kỳ đầu tiên** bất biến bị phá vỡ, không bị che lấp bởi lỗi kéo theo về sau |
| Sai lệch timing chu kỳ Hình 6-1 / Hình 7-1 (`C1..C3`), bọt ẩn làm giảm thông lượng 1 beat/chu kỳ | **Waveform (`WAVES=1` → `waves.fst` / Questa GUI)** | Cần nhìn trực quan độ lệch 1 chu kỳ dọc pipeline: `clk`, `i_*_start`, `o_*_busy`, `m_axi_ar*/r*`, `m_axi_aw*/w*/b*`, `o_spm_wr_*`, `o_spm_rd_*`, `i_spm_rd_rvalid`, `o_*_done` |
| Tranh chấp thứ tự `AW` vs `WLAST` (`D2`) hoặc kẹt credit WFIFO (`D3`) | **SVA (`AS-04`, `AS-09`) + Waveform** | SVA báo ngay sai lệch beat/credit; Waveform xác định rõ chu kỳ `o_spm_rd_valid`, `i_spm_rd_rvalid`, `m_axi_wvalid/wready/wlast`, `m_axi_awvalid/awready` |
| Cửa sổ bỏ beat dư khi `rlast` trễ (`F3`) hoặc biên chuyển trạng thái khi abort trùng `rlast`/`bvalid` (`G1`, `G2`) hoặc `start` trùng `done`/`error` (`E3`) | **Waveform** | Rất nhạy với cạnh clock (`<=` vs combinational); mở `i_*_abort`, `m_axi_rvalid/rready/rlast`, `o_spm_wr_valid`, `o_desc_valid`, `m_axi_bvalid`, `o_*_busy/done/error` |
| Lỗi dữ liệu hoặc sai địa chỉ 2D trên lệnh random (`SEED`/`data_seed`) | **Scoreboard log → tái hiện bằng `make sim ... WAVES=1`** | Log in rõ `burst_idx`, `(r, w)`, `dram_addr`, `spm_addr`, `exp` vs `act`; chạy lại đúng `TC` + `SEED` với `WAVES=1` để soi đúng chu kỳ lỗi |

---

## 7. Bản đồ Directed Testcases & Mức độ bao phủ

| TC ID | Nhóm & Corner case chính | Trạng thái | Điều kiện PASS |
|---|---|---|---|
| `TC_DMA_001` | `G5`, `G6` — Async `rst_n`, `i_soft_clr` khi rảnh, reset giữa chừng & phục hồi | Đã có | Mọi output về đúng giá trị reset trước posedge; `AS-08`/`AS-11` đạt; lệnh kế tiếp chạy đúng |
| `TC_DMA_002` | `B1`, `B2`, `B3` — Kênh đọc `FETCH`, `LOAD_A`, `LOAD_B`, `LOAD_BIAS` (2 bank, liên tục & strided) | Đã có | AR burst khớp golden; địa chỉ & dữ liệu SPM/DESC đúng 100%; bank kia không bị chạm |
| `TC_DMA_003` | `B1`, `B2`, `B3`, `A6` — Kênh ghi `STORE_C` INT32 & INT8 (2 bank, liên tục, strided, `32×32=1024w`) | Đã có | AW burst & thứ tự đọc SRAM khớp; dữ liệu DRAM đúng; vùng hở strided giữ nguyên sentinel |
| `TC_DMA_004` | `A1`, `A2`, `A3`, `A6`, `A7`, `B4` — 3 ví dụ mục 5, `0x0FFC`, `0x0FC0` vừa khít biên 4 KiB, strided cắt 4 KiB, `1×1`, `FETCH` khi `MAX_BURST_BEATS` nhỏ (chạy với `16`, `4`, `1`, `256`) | Đã triển khai & PASS | Mọi burst khớp công thức `min(rem, MAX_BURST_BEATS, 1024 - a[11:2])`, `AS-02` đạt |
| `TC_DMA_005` | `C1`, `C2`, `C3` — Timing chính xác Hình 6-1, Hình 7-1, thông lượng 1 beat/chu kỳ và khoảng cách giữa 2 burst | Đã triển khai & PASS | Mọi mốc chu kỳ `t+1`, `t+2`, `t+4`, `t+7`, `t+8`, `t+10` và inter-burst gap khớp chính xác 0 sai số |
| `TC_DMA_006` | `D1..D6` — Backpressure AXI, W-before-AW, WFIFO đầy 4, bubble R, trễ B, `i_spm_wr_ready` stall | Đã triển khai & PASS | `AS-01`/`AS-04`/`BB-04` đạt; dữ liệu 100% đúng |
| `TC_DMA_007` | `E1`, `E2` — 4 điều kiện tham số không hợp lệ (`AS-10`) & bỏ qua `start` khi bận | Đã triển khai & PASS | Đúng `t+1` báo `error=1, busy=1`, 0 giao dịch bus/SRAM; `start` khi bận không ảnh hưởng lệnh đang chạy |
| `TC_DMA_008` | `F1`, `F2`, `F3` — Lỗi đọc `rresp` (1/2/3), `rlast` sớm, `rlast` trễ trên SRAM & FETCH, giữ dữ liệu beat lỗi, phục hồi | Đã triển khai & PASS | Đúng `o_rd_error=1`, không AR mới, beat lỗi vẫn trong SRAM, beat dư bị loại |
| `TC_DMA_009` | `F5` — Lỗi ghi `bresp` (1/2/3), dừng biên burst, xóa WFIFO & phục hồi | Đã triển khai & PASS | Đúng `o_wr_error=1`, không AW mới, lệnh kế tiếp không có dữ liệu cũ |
| `TC_DMA_010` | `G1`, `G2`, `G3` — Abort đọc/ghi (giữ mức & xung 1 chu kỳ), abort đơn → `done`, abort + lỗi → `error`, phục hồi | Đã triển khai & PASS | `AS-06` đạt, burst đang dở hoàn tất, `done`/`error` đúng quy tắc |
| `TC_DMA_011` | `H1`, `H3` — Full-duplex RD + WR song song, cách ly lỗi & abort giữa hai kênh | Đã triển khai & PASS | Cả 2 kênh hoàn tất độc lập, không ảnh hưởng chéo |
| `TC_DMA_012` | `A2`, `A4`, `A5`, `A7`, `C4`, `E3` — **Biên địa chỉ & ranh giới chu kỳ**: `stride=16'hFFFC`/`16'h8000`, `stride=4*rwords+4`, `base=0x8000_0000`/`0xFFFF_EFF8`, `32×1`/`1×32`, `start` đúng chu kỳ `done`, back-to-back 0 chu kỳ trống sau `done`/`error` | Đã triển khai & PASS | Không lỗi mở rộng dấu 16/32-bit; `start` tại `FIN` bị bỏ qua; lệnh nối liền 0 chu kỳ rảnh chạy đúng |
| `TC_DMA_013` | `F1..F5`, `G1`, `G2`, `G4` — **Góc cạnh lỗi & abort sát biên**: lỗi `rresp` ở beat cuối burst cuối, `bresp` ở burst cuối, `rlast` trễ trên burst 1 beat (`exp=1`), `rlast` sớm ở beat 0, lỗi kép `rresp` + `rlast`, abort lúc `IDLE`/`start`, abort trong `WR_RESP` và đúng chu kỳ `rlast` | Đã triển khai & PASS | Đúng `error`/`done`, không kẹt FSM, không AR/AW lọt, phục hồi sạch |
| `TC_DMA_014` | `H2`, `G6`, `D2` — **Chuỗi pha giống Main FSM** (`FETCH → LOAD_BIAS → LOAD_A → LOAD_B` chồng `STORE_C` INT32/INT8) + `AW` bắt tay cùng chu kỳ `WLAST` + `i_soft_clr` sau ERROR | Đã triển khai & PASS | Toàn chuỗi hoàn tất sạch, coverage `AW==WLAST`, `W<AW`, `WFIFO_FULL`, `CONC` đều đạt |
| `random_s101..s103` | Mục 5 — Random có ràng buộc ép biên 4 KiB, `stride` lớn, `base[31]=1`, lỗi/abort/INV/SOFT_CLR/full-duplex, đa `SEED` (độc lập hoàn toàn khỏi `gemm_dma_model.py`) | Đã triển khai & PASS (9/9 lượt) | 0 lỗi SVA, 0 lỗi scoreboard trên mọi data seed × simulation seed |
| Elaboration check | `A8` — Negative compile test `MAX_BURST_BEATS=0` và `MAX_BURST_BEATS=257` | Đã xác nhận (Verilator `rc=1`) | Verilator từ chối lúc elaboration (không biên dịch lọt) |

---

## 8. Trạng thái hoàn thiện môi trường

- [x] Module SVA black-box độc lập `src/tb/unit/dma_engine/dma_sva_checker.sv` (`AS-01..AS-11`, `BB-01..BB-08`, `cover property` & bộ đếm coverage).
- [x] Đủ 14 directed TC (`TC_DMA_001`..`TC_DMA_014`) + `TC_DMA_004` chạy 4 cấu hình `MAX_BURST_BEATS = 16, 4, 1, 256` (17 lượt trong `pat.list`) + kiểm elaboration âm (`0`, `257`).
- [x] Generator `model/gen/gen_dma_engine_tc.py` độc lập hoàn toàn với `gemm_dma_model.py`, áp dụng phân bố ép góc cạnh (Mục 5.2), đã sinh và regress `random_s101..s103` × `SEEDS=1,7,13` (9/9 PASS).
