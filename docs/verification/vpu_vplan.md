# Verification Plan — `gemm_vpu` (Spec-Driven, Black-Box)

## 1. Phạm vi, nguồn đặc tả và nguyên tắc khách quan

- **DUT**: `gemm_vpu` (tham số `P = 8`, `MUL_STAGES = 1`; `localparam LAT = 3 + MUL_STAGES = 4`, khớp `gemm_pkg::VPU_LATENCY`).
- **Cấu trúc module con**: `gemm_vpu_lane` (`× 8` bằng `generate`) và `gemm_vpu_requant` (bên trong mỗi lane).
- **Nguồn đặc tả duy nhất (không phụ thuộc RTL và không dẫn xuất vplan từ `model/gemm_vpu_model.py`)**:
  - `docs/modules/vpu/latex/main.tex` (baseline v1.0)
  - `docs/modules/systolic_array/latex/main.tex` (lịch xả đoạn hàng `D_n(r)` và thời điểm `o_pe_done = D_last + LAT + 1`)
  - `docs/modules/local_sram/latex/main.tex` (cổng đọc BIAS độ trễ 1 chu kỳ và ngữ nghĩa cổng ghi C INT32 / INT8 theo byte enable)
  - `docs/system/latex/sections/s5_luong_van_hanh.tex` (ổn định cấu hình trong pha COMPUTE, trình tự soft reset)
  - `docs/decisions/latex/main.tex` (D-04, D-05, D-06, D-20, D-21, D-26, D-27, D-33, D-35)
- **Nguyên tắc phân tách kiểm chứng**:
  - Mọi hạng mục kiểm tra, corner case số học, assertion và lịch timing được rút trực tiếp từ đặc tả.
  - Golden reference trong testbench SV và generator Python được triển khai trực tiếp từ công thức toán học chuẩn trong mục 1 & 5.2 của spec (`acc = s32(c + bias)`, `prod = acc * M0`, `y = (prod + 2^(30+sh)) >>> (31+sh)`, ReLU, clamp `[-128, 127]`), độc lập với `model/gemm_vpu_model.py`.
- **Ranh giới điều kiện hợp lệ (mục 3 & 8 spec VPU)**:
  - **VPU không có đầu ra lỗi** và không có `ready` (backpressure).
  - **Môi trường / Array / FSM bảo đảm**: `i_row_col[2:0] == 3'b000` khi `i_row_valid = 1` (`AS-01`); `i_row_mask` khác 0 và là chuỗi bit 1 liên tiếp từ bit 0 (`AS-02`); 4 tín hiệu cấu hình (`i_post_en`, `i_relu_en`, `i_quant_m0`, `i_quant_shift`) giữ ổn định suốt khi pipeline có phần tử hợp lệ (`AS-04`); SRAM trả `i_bias_rd_data` đúng 1 chu kỳ sau `o_bias_rd_en = 1`.
  - **VPU bảo đảm**: độ trễ cố định `LAT = 4` ở cả 2 chế độ (`AS-06`); không bao giờ đọc BIAS khi `i_post_en = 0` (`AS-03`); `o_c_wr_fmt == i_post_en` khi `o_c_wr_en = 1` (`AS-05`); bit `[255:64]` bằng 0 ở chế độ INT8; lane bị mask không lan sang lane hợp lệ; khớp từng bit công thức chuẩn trên toàn miền INT32 × INT32 × sh ∈ `[0..31]`.

---

## 2. Đánh giá khả năng dùng SVA trên Verilator 5.020 và QuestaSim

Tương tự môi trường `gemm_dma_engine`, đã kiểm nghiệm trên **Verilator 5.020** (`--binary --timing --assert`):

| Cú pháp SystemVerilog Assertion | Verilator 5.020 | QuestaSim | Cách áp dụng trong môi trường VPU |
|---|---|---|---|
| Immediate `assert (cond) else ...` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng trong kiểm tra async reset & procedural checker |
| Concurrent `assert property (@(posedge clk) disable iff (!rst_n) a \|-> b)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng trực tiếp cho `AS-01..AS-06`, `BB-01..BB-07` |
| Concurrent `assert property (@(posedge clk) disable iff (!rst_n) a \|=> b)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng cho `BB-06` (`i_soft_clr \|=> !o_c_wr_en`) |
| `$onehot(...)`, `$stable(...)`, `$isunknown(...)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng cho `AS-02`, `AS-04`, `BB-04`, `BB-07` |
| `cover property (@(posedge clk) disable iff (!rst_n) expr)` | Hỗ trợ đầy đủ | Hỗ trợ đầy đủ | Dùng thu thập functional coverage cho chế độ, mask, ReLU, clamp, soft_clr |
| Gán biến module trực tiếp trong `else` của `assert property` | **Lỗi nội bộ** (`V3Localize`) | Hỗ trợ | **Tránh**: luôn gọi `task sva_fail(...)` hoặc `$error(...)` |
| Sequence đa chu kỳ `##4` trong `AS-06` | **Không hỗ trợ** (`%Error-UNSUPPORTED`) | Hỗ trợ đầy đủ | Quy đổi tương đương bằng shift-register 4 bit `exp_vld_sr[3:0]` + `o_c_wr_en === exp_vld_sr[3]` (chạy trên cả 2 simulator) |

**Kiến trúc SVA hai lớp**:
1. **RTL SVA tích hợp (`src/rtl/vpu/gemm_vpu.sv`, bọc trong `` `ifdef SIM ``)**: thực thi đủ `AS-01 .. AS-06` theo mục 8.2 spec VPU để tự bảo vệ ngay cả khi ghép vào `gemm_accel_top`.
2. **Black-box SVA Checker độc lập (`src/tb/unit/vpu/sva/vpu_sva_checker.sv`)**: chỉ nối vào các port ngoài của `gemm_vpu`, kiểm tra đồng thời `AS-01 .. AS-06`, `BB-01 .. BB-08` và bộ đếm + `cover property` functional coverage.

---

## 3. Ma trận Assertion & Protocol Checker (SVA + Black-Box)

### 3.1. 7 Assertion bắt buộc trong Spec (`AS-01` .. `AS-07`)

| Mã | Yêu cầu từ Spec (mục 8) | Biểu diễn SVA khả chuyển (Verilator 5.020 + Questa) | Phạm vi quan sát | Vai trò debug |
|---|---|---|---|---|
| `AS-01` | `i_row_valid` → `i_row_col[2:0] == 0` | `i_row_valid \|-> (i_row_col[2:0] == 3'b000)` | RTL + Black-box | **SVA bắt tức thời** cột đầu không chia hết cho 8 |
| `AS-02` | `i_row_valid` → `(i_row_mask != 0) && $onehot({1'b0, i_row_mask} + 9'd1)` | `i_row_valid \|-> ((i_row_mask != 8'h00) && $onehot({1'b0, i_row_mask} + 9'd1))` | RTL + Black-box | **SVA bắt tức thời** mask rỗng hoặc không liên tiếp từ bit 0 |
| `AS-03` | `o_bias_rd_en` → `i_post_en` | `o_bias_rd_en \|-> i_post_en` | RTL + Black-box | **SVA bắt tức thời** lỗi đọc BIAS khi `POST_EN = 0` |
| `AS-04` | `(vld1 \|\| vld2 \|\| vld3 \|\| o_c_wr_en)` → `$stable` của cả 4 tín hiệu cấu hình | Dùng `vld1..vld3, o_c_wr_en` trong RTL và gương `vld_sr[3:0]` trong black-box: `(\|vld_sr) \|-> ($stable(i_post_en) && $stable(i_relu_en) && $stable(i_quant_m0) && $stable(i_quant_shift))` | RTL + Black-box | **SVA bắt tức thời** đổi cấu hình khi pipeline chưa rỗng |
| `AS-05` | `o_c_wr_en` → `o_c_wr_fmt == i_post_en` | `o_c_wr_en \|-> (o_c_wr_fmt === i_post_en)` | RTL + Black-box | **SVA bắt tức thời** sai định dạng ghi C |
| `AS-06` | `o_c_wr_en` ↔ `i_row_valid` trễ đúng `LAT = 4` chu kỳ (khi không có `i_soft_clr`) | `o_c_wr_en === vld_sr[LAT-1]` với `vld_sr` dịch `i_row_valid` và xóa về 0 khi `!rst_n` hoặc `i_soft_clr` | RTL + Black-box | **SVA bắt tức thời** sai độ trễ pipeline hoặc rơi/thêm lệnh ghi |
| `AS-07` | Trong `gemm_accel_top`: `u_array.o_pe_done` → pipeline VPU rỗng | Kiểm tra tương đương ở unit TB khi mô phỏng lịch xả array: tại chu kỳ `D_last + LAT + 1`, mọi bit hợp lệ `vld_sr == 4'b0000` và `o_c_wr_en == 1'b0` | Top-level (và tương đương ở unit TC) | Xác nhận không còn ghi C trễ sau `pe_done` |

### 3.2. Black-Box Interface Assertions bổ sung từ Spec (`BB-01` .. `BB-07`)

| Mã | Trích dẫn Spec | Biểu diễn SVA | Lý do cần thiết |
|---|---|---|---|
| `BB-01` | Mục 3: `o_bias_rd_en = i_row_valid && i_post_en` (tổ hợp trong chu kỳ D) | `o_bias_rd_en === (i_row_valid && i_post_en)` | Kiểm cả hai chiều: không bỏ sót đọc BIAS khi cần và không đọc thừa |
| `BB-02` | Mục 3: `o_bias_rd_col = i_row_col` khi đọc bias | `o_bias_rd_en \|-> ((o_bias_rd_col === i_row_col) && (o_bias_rd_col[2:0] == 3'b000))` | Bắt lỗi trễ 1 chu kỳ hoặc sai cột đọc BIAS |
| `BB-03` | Mục 3 & 5.3: khi `o_c_wr_en && o_c_wr_fmt` (INT8), bit `[255:64]` phải bằng 0 | `(o_c_wr_en && o_c_wr_fmt) \|-> (o_c_wr_data[255:64] === 192'd0)` | Bắt lỗi sót dữ liệu rác ở 192 bit cao khi đóng gói INT8 |
| `BB-04` | Mục 3 & 5.3: metadata ghi C khớp đúng `i_row_idx`, `i_row_col`, `i_row_mask` trễ đúng `LAT = 4` chu kỳ | `o_c_wr_en \|-> ((o_c_wr_row === row_sr[LAT-1]) && (o_c_wr_col === col_sr[LAT-1]) && (o_c_wr_mask === mask_sr[LAT-1]))` | Bắt lỗi lệch tầng thanh ghi metadata so với đường dữ liệu |
| `BB-05` | Mục 3: khi `o_c_wr_en`, `o_c_wr_col[2:0] == 0` và `o_c_wr_mask` hợp lệ khác 0 | `o_c_wr_en \|-> ((o_c_wr_col[2:0] == 3'b000) && (o_c_wr_mask != 8'h00) && $onehot({1'b0, o_c_wr_mask} + 9'd1))` | Bảo vệ cổng ghi buffer C của SRAM |
| `BB-06` | Mục 7: `i_soft_clr = 1` xóa sạch pipeline ở cạnh lên cuối chu kỳ đó | `i_soft_clr \|=> !o_c_wr_en` (kết hợp `AS-06` bảo đảm 0 lệnh ghi giả trên cả 4 chu kỳ sau) | Bắt lỗi sót phần tử trong V1..V3 sau soft clear |
| `BB-07` | Mục 7 & 8 (D-21): không X/Z trên `o_c_wr_en` sau reset; khi `o_c_wr_en = 1`, không X/Z trên `fmt/row/col/mask` | `!$isunknown(o_c_wr_en)` và `o_c_wr_en \|-> !$isunknown({o_c_wr_fmt, o_c_wr_row, o_c_wr_col, o_c_wr_mask})` | Bắt thiếu giá trị reset trên chuỗi bit hợp lệ hoặc lan X |

---

## 4. Phân tích sâu Corner Cases theo Spec & Phương pháp Debug

### Nhóm A — Số học Requantize, Làm tròn nửa lên, Độ rộng 34/33-bit, ReLU & Kẹp INT8 (Mục 1, 5.2, D-27)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `A1` | Trường hợp lỗi độ rộng kinh điển D-27: `acc = -2^31`, `M0 = -2^31`, `sh = 0` (`prod = +2^62`, `t = +2^32`, `y = +2^31` → `Y = +127`); đối xứng `acc = -2^31`, `M0 = 2^31 - 1`, `sh = 0` (`Y = -128` hoặc `0` với ReLU) | Bắt lỗi cắt `t` về 32 bit (cho sai `Y = 0` thay vì `+127`) hoặc tràn cộng `t + 1` | Scoreboard bit-exact | Log từng lane `(c, bias, acc, M0, sh, exp, act)` |
| `A2` | Cộng bias 32-bit wrap mod $2^{32}$ (không saturate): `(2^31-1) + 1 = -2^31`, `(-2^31) + (-1) = 2^31-1`, `(-2^31) + (-2^31) = 0`, `(-1) + 1 = 0` | Xác nhận `acc` wrap đúng 32 bit có dấu theo D-27 | Scoreboard bit-exact | Log lane mismatch |
| `A3` | Làm tròn nửa lên về $+\infty$ tại mọi điểm chính giữa `prod = ±(2q+1)·2^(30+sh)` và các lân cận `prod ± 1` (ví dụ `+0.5 → +1`, `-0.5 → 0`, `-1.5 → -1`, `-127.5 → -127`, `-128.5 → -128`, `+126.5 → +127`) | Phân biệt chính xác half-up với round-away-from-zero, round-to-even, truncation | Scoreboard bit-exact | Log giá trị biên `prod`, `t`, `y` |
| `A4` | Quét đủ toàn bộ 32 mức dịch `sh = 0 .. 31` với cả số dương, số âm, 0, và tập `M0` biên (`0, 1, -1, 2^30, 2^31-1, -2^31, 1717986918`), cả `RELU = 0` và `RELU = 1` | Bắt lỗi bảng mux 32 vị trí / độ rộng bộ dịch `30 + sh` tại biên `sh = 0` và `sh = 31` | Scoreboard + Coverage `sh[0..31]` | Log `sh`, `M0`, `exp`, `act` |
| `A5` | Biên ReLU và kẹp INT8: `y ∈ {-130, -129, -128, -127, -2, -1, 0, 1, 126, 127, 128, 129}` ở cả `RELU_EN = 0` và `RELU_EN = 1` | Bắt lỗi `>` vs `>=`, `<` vs `<=`, thứ tự ReLU trước/sau kẹp | Scoreboard + Coverage clamp/ReLU | Log `y`, `relu`, `exp`, `act` |
| `A6` | Đảo dấu với `M0 < 0`: `acc > 0, M0 < 0` (tích âm) và `acc < 0, M0 < 0` (tích dương) | Bắt lỗi nhân không dấu (`unsigned`) hoặc thiếu mở rộng dấu `M0` lên 64 bit | Scoreboard bit-exact | Log `acc`, `M0`, `prod` |

### Nhóm B — Chế độ Bypass (`POST_EN = 0`), Post-Processing (`POST_EN = 1`) & Đóng gói Buffer C (Mục 1, 3.3, 5.3, 6.1)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `B1` | Chế độ bypass `POST_EN = 0`: dữ liệu INT32 đầy đủ (`-2^31`, `2^31-1`, `0`, `-1`, mẫu bit xen kẽ) đi thẳng, `o_c_wr_fmt = 0`, `o_bias_rd_en = 0` bất kể `i_relu_en`, `i_quant_m0`, `i_quant_shift` | Xác nhận bypass giữ nguyên 32 bit không bị lượng tử hóa và không đọc BIAS | `AS-03`, `AS-05` + Scoreboard C SRAM | Log word INT32 & `o_bias_rd_en` |
| `B2` | Chế độ `POST_EN = 1`: đóng gói 8 byte vào `o_c_wr_data[63:0]`, bit `[255:64] == 0`, ghi đúng 2 word `{i, j0/4}` và `{i, j0/4 + 1}` theo byte-enable của mask | Xác nhận thứ tự byte little-endian `lane c → [8c +: 8]` và zero-padding 192 bit cao | `BB-03` (SVA) + Scoreboard C SRAM | Waveform `o_c_wr_data` |
| `B3` | Ví dụ chuẩn mục 6.1 của spec (`M=2, N=8, K=4`, `M0=1717986918`, `sh=5`, `bias=(500,-300,200,-1000,100,3000,-50,25)`) cho cả `POST_EN = 1` và `POST_EN = 0` | Đối chiếu 1-1 từng byte và từng word (`0x000B000B`, `0x0100191B`, `0x0001000F`, `0x01004D00`) với bảng 6-3 spec | Scoreboard + kiểm word cứng theo spec | So sánh từng lane với bảng 6-3 |

### Nhóm C — Timing chính xác từng chu kỳ (`LAT = 4`), Thông lượng & Lịch Array (Mục 6, Hình 6-1, D-05, D-06)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `C1` | Hình 6-1: 2 đoạn hàng liên tiếp ở `D = 1` và `D = 2` (`POST_EN = 1`) → `o_bias_rd_en` ở `1, 2`, `i_bias_rd_data` ở `2, 3`, `o_c_wr_en` ở `5, 6` (`D + 4`) | Khớp tuyệt đối từng chu kỳ với Hình 6-1 | Timing check trong TC + `AS-06` | **Waveform (`WAVES=1`)**: đối chiếu trực tiếp Hình 6-1 |
| `C2` | Xác nhận đường tổ hợp `o_bias_rd_en` / `o_bias_rd_col` (đổi trong cùng chu kỳ D trước posedge) và bản chất thanh ghi của mọi `o_c_wr_*` (không đổi khi input đổi giữa chu kỳ) | Đảm bảo đúng mục 3.2 & 8.1 (chỉ cổng đọc bias là tổ hợp) | Kiểm tra trước posedge (`#1`) trong TC | **Waveform** |
| `C3` | Thông lượng đỉnh 1 đoạn hàng/chu kỳ liên tục (128 đoạn liên tiếp = toàn ma trận `32×32` không có bọt) và các mẫu có khoảng trống (gap 1, 2, 3, 4, 5 chu kỳ; nhịp 1-0-1-0) | Đảm bảo pipeline không bao giờ stall, không trộn metadata hay bias giữa 2 đoạn liên tiếp | `AS-06`, `BB-04` + Scoreboard | Waveform dọc chuỗi `vld1..o_c_wr_en` |
| `C4` | Lịch xả chuẩn của systolic array (`D_n(r) = 1 + n·max(K,8) + K + 8 + 1 + r`) cho các kích thước bảng 6-2: `(32,32,32)` (534 cyc), `(20,12,8)` (66 cyc), `(8,8,4)` (26 cyc), `(2,8,4)` (20 cyc) | Xác nhận lần ghi cuối kết thúc ở `D_last + 4`, pipeline hoàn toàn rỗng ở `pe_done = D_last + 5` (tương đương `AS-07`) | Timing check + Scoreboard C SRAM | Log tổng chu kỳ & trạng thái `o_c_wr_en` tại `pe_done` |

### Nhóm D — Mask, Biên ma trận (`M, N` không chia hết cho 8) & Cách ly Lane / X (Mục 3, 8, D-26)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `D1` | Đủ 8 giá trị mask hợp lệ theo `AS-02` (`8'h01`, `03`, `07`, `0F`, `1F`, `3F`, `7F`, `FF`), quét toàn bộ cột đầu `j0 ∈ {0, 8, 16, 24}` và hàng `i ∈ 0..31` | Bảo đảm bit mask truyền đúng qua 4 tầng và SRAM chỉ ghi đúng lane `mask[c] = 1` | `AS-02`, `BB-04`, `BB-05` + Scoreboard sentinel C | Log mask và ô sentinel bị ghi đè |
| `D2` | Cách ly lane bị mask: đặt giá trị độc/cực trị (và `X` trên simulator 4-trạng thái) vào lane `mask[c] = 0` trên cả `i_row_data` và `i_bias_rd_data` | Bắt mọi rò rỉ giữa các lane hoặc làm hỏng các byte/word không thuộc mask trong C SRAM | Scoreboard C SRAM + `BB-03`, `BB-07` | Log dữ liệu các lane lân cận |
| `D3` | Cách ly `i_bias_rd_data` khi `POST_EN = 0`: đưa dữ liệu rác / `X` vào `i_bias_rd_data` trong lúc `i_post_en = 0` | Xác nhận mux `acc2 <= i_post_en ? c1 + i_bias : c1` chặn hoàn toàn `i_bias` | Scoreboard + `AS-03`, `BB-07` | Waveform `c1`, `acc2`, `o_c_wr_data` |
| `D4` | Ma trận biên theo D-26 (`M ∈ {1, 2, 7, 8, 9, 20, 31, 32}`, `N ∈ {4, 8, 12, 20, 28, 32}`) ở cả INT32 & INT8 | Mỗi phần tử hợp lệ ghi đúng 1 lần; mọi ô ngoài `(M, N)` giữ nguyên sentinel | Scoreboard write-once + sentinel | Log `(i, j)` thiếu / ghi đè |

### Nhóm E — Chuyển job liên tiếp & Không giữ trạng thái giữa các tác vụ (Mục 1, 3, `AS-04`)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `E1` | Chạy nối tiếp nhiều job đổi chế độ `POST=1/RELU=1 → POST=0 → POST=1/RELU=0 → POST=1/RELU=1` không qua reset; đổi cấu hình ngay chu kỳ sớm nhất hợp lệ `D_last + 5` | Xác nhận không rò trạng thái giữa các job và không vi phạm `AS-04` | `AS-04`, `AS-05` + Scoreboard | Waveform tại biên chuyển job |
| `E2` | Đổi `M0`, `sh`, bảng bias khác nhau giữa các job liên tiếp sau các job bị bão hòa nặng (`+127`/`-128`) | Bảo đảm dữ liệu cũ trong `c1/acc2/prod3` không ảnh hưởng job mới | Scoreboard bit-exact | Log job 2 |

### Nhóm F — Reset bất đồng bộ (`rst_n`) & Soft Clear đồng bộ (`i_soft_clr`) (Mục 7, D-21, D-33)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `F1` | `rst_n = 0` bất đồng bộ (kiểm trước posedge kế) khi pipeline đầy 4 tầng (`vld1=vld2=vld3=o_c_wr_en=1`) | `o_c_wr_en` về 0 tức thì trước cạnh lên; sau khi nhả reset không còn lệnh ghi tồn đọng; job mới chạy đúng | Reset checker + `AS-06`, `BB-07` | **Waveform**: soi thời điểm async trước posedge |
| `F2` | `i_soft_clr = 1` (xung 1 chu kỳ) khi: (i) rảnh; (ii) có 1, 2, 3 đoạn đang trong V1..V3; (iii) pipeline đầy 4 tầng (đồng thời `o_c_wr_en = 1` và `i_row_valid = 1` tại chính chu kỳ `i_soft_clr = 1`) | Lệnh ghi đang ở V4 tại chu kỳ `i_soft_clr = 1` vẫn xuất hiện ở chu kỳ đó (đúng mục 7.1), còn mọi đoạn ở V1..V3 và đoạn đang vào ở chu kỳ đó đều bị hủy; chu kỳ kế `o_c_wr_en = 0`; chu kỳ `t+1` có thể đổi cấu hình và nạp job mới ngay lập tức | `AS-04`, `AS-06`, `BB-06` + Scoreboard | **Waveform**: soi 5 chu kỳ quanh `i_soft_clr` |
| `F3` | Hai xung `i_soft_clr` gần nhau & `i_soft_clr` ngay sau `rst_n` | Không sinh `o_c_wr_en` giả, phục hồi sạch | `AS-06`, `BB-06` | Waveform |

### Nhóm G — Kiểm tra Tham số Elaboration (Mục 2, D-04, D-05)

| ID | Corner case từ Spec | Ý nghĩa kiểm chứng | Bắt lỗi chính | Debug khi fail |
|---|---|---|---|---|
| `G1` | Tham số `P = 4` (khác 8) | Phải bị chặn lúc elaboration bằng `$error` | Negative compile check (Verilator `rc = 1`) | Log compile |
| `G2` | Tham số `MUL_STAGES = 2` (khác 1 và lệch `VPU_LATENCY`) | Phải bị chặn lúc elaboration bằng `$error` | Negative compile check (Verilator `rc = 1`) | Log compile |

---

## 5. Kế hoạch Kiểm thử Random có Ràng buộc (Constrained-Random Plan)

### 5.1. Hai trục seed độc lập
- **Data seed (`--seed` trong `model/gen/gen_vpu_tc.py`)**: sinh chuỗi lệnh trong `stim.txt` (cấu hình job `POST_EN`, `RELU_EN`, `M0`, `sh`, kích thước `M, N`, bảng bias, các đoạn hàng dữ liệu biên/ngẫu nhiên, các kịch bản `SOFT_CLR`, `RESET`, `HALFWAY`) kèm `meta.json` để tái hiện 100%.
- **Simulation seed (`SEED` trong `make sim` / `SEEDS` trong `make regress`)**: quyết định lịch khoảng trống (gap/burstiness) giữa các đoạn hàng vào và dữ liệu nhiễu trên các lane bị mask (`mask[c] == 0`) ở runtime.

### 5.2. Phân bố & Ràng buộc ép biên (Corner-Biased Randomization)

Generator `model/gen/gen_vpu_tc.py` độc lập với `model/gemm_vpu_model.py`, áp dụng phân bố trọng số ép góc cạnh:

| Thuộc tính | Ràng buộc hợp lệ theo Spec | Phân bố trọng số ép góc cạnh |
|---|---|---|
| **Loại tác vụ** | `JOB`, `HALFWAY_JOB`, `SOFT_CLR_MID`, `RST_MID` | `JOB` 72%, `HALFWAY_JOB` 14%, `SOFT_CLR_MID` 9%, `RST_MID` 5% |
| **Chế độ (`post_en`, `relu_en`)** | `post_en ∈ {0, 1}`, `relu_en ∈ {0, 1}` | `(1,1)` 35%, `(1,0)` 35%, `(0,0)` 20%, `(0,1)` 10% (kiểm `relu_en` bị bỏ qua khi `post_en = 0`) |
| **`M0` (INT32 có dấu)** | Mọi giá trị `[-2^31, 2^31-1]` | 40% từ tập biên `{-2^31, -2^31+1, -1, 0, 1, 2^30, 2^31-1, 1717986918}`, 60% ngẫu nhiên toàn miền 32-bit |
| **`sh` (5-bit không dấu)** | `0 .. 31` | 30% từ tập biên `{0, 1, 15, 16, 30, 31}`, 70% đều trên `0..31` |
| **Dữ liệu `C[i][j]` & `bias[j]`** | INT32 có dấu | Trộn 30% cực trị biên (`-2^31, 2^31-1, 0, ±1, ±2^19`, cặp gây wrap `acc`), 70% miền thường `[-2^19, 2^19]` và `[-5000, 5000]` |
| **Kích thước `(M, N)`** | `M ∈ 1..32`, `N ∈ {4, 8, 12, 16, 20, 24, 28, 32}` (cộng thêm mask tùy ý hợp lệ `AS-02` trong `HALFWAY_JOB`) | 40% kích thước biên (`M ∈ {1, 2, 7, 8, 9, 31, 32}`, `N ∈ {4, 8, 12, 28, 32}`), 60% đều |
| **Lịch đến (`pattern`)** | 1 đoạn/chu kỳ không backpressure | Trộn back-to-back 0 gap, lịch xả array `D_n(r)`, và khoảng trống ngẫu nhiên theo `SEED` |

### 5.3. Mục tiêu Functional Coverage (`cover property` / TB bins)

Bộ directed + random regression cần đạt 100% hit ở các bin sau:
- `COV_MODE`: đủ 4 tổ hợp `(i_post_en, i_relu_en) ∈ {(0,0), (0,1), (1,0), (1,1)}` khi `o_c_wr_en = 1`.
- `COV_SHIFT`: hit đủ toàn bộ 32 giá trị `i_quant_shift ∈ 0..31` khi `o_c_wr_en && o_c_wr_fmt`.
- `COV_MASK`: hit đủ 8 giá trị mask hợp lệ (`8'h01, 03, 07, 0F, 1F, 3F, 7F, FF`) trên `o_c_wr_mask`.
- `COV_COL`: hit đủ 4 cột đầu `j0 ∈ {0, 8, 16, 24}` trên cả `o_bias_rd_col` và `o_c_wr_col`.
- `COV_CLAMP`: hit bão hòa dương (`+127`), bão hòa âm (`-128`, khi `relu=0`), chặn về `0` do ReLU (`relu=1`), và miền không bão hòa `(-128 < Y < 127)`.
- `COV_B2B`: `i_row_valid` liên tiếp ≥ 2 chu kỳ và `o_c_wr_en` liên tiếp ≥ 2 chu kỳ (thông lượng 1 đoạn/chu kỳ).
- `COV_CLEAR`: `i_soft_clr` khi rảnh, `i_soft_clr` khi pipeline đang có dữ liệu (`vld_sr != 0`), và `i_soft_clr` trùng `o_c_wr_en = 1`.

---

## 6. Chiến lược Debug: SVA vs Waveform (FST/WLF)

| Loại lỗi / Hiện tượng | Công cụ debug ưu tiên | Lý do & Bộ tín hiệu cần mở khi xem Waveform |
|---|---|---|
| Vi phạm độ trễ `LAT = 4` (`AS-06`), đọc BIAS khi `POST_EN = 0` (`AS-03`), sai `fmt` (`AS-05`), đổi cấu hình khi bận (`AS-04`), rác 192 bit cao (`BB-03`), lệch metadata (`BB-04`) | **SVA (`vpu_sva_checker.sv` + RTL SVA)** | SVA báo chính xác chu kỳ đầu tiên bất biến bị vi phạm |
| Sai lệch bit số học (làm tròn nửa lên, tràn 32-bit ở `t`, mở rộng dấu `M0`, wrap `acc2`) | **Scoreboard log chi tiết từng lane** | Log in rõ `row, col, lane, c, bias, acc32, M0, sh, relu, exp, act` để soi công thức ngay |
| Lệch 1 chu kỳ ở đường bias tổ hợp hoặc timing Hình 6-1 / `i_soft_clr` giữa đường ống | **Waveform (`WAVES=1` → `waves.fst`)** | Mở `clk`, `rst_n`, `i_soft_clr`, `i_post_en`, `i_row_valid`, `i_row_idx`, `i_row_col`, `o_bias_rd_en`, `o_bias_rd_col`, `i_bias_rd_data`, `vld1..3`, `c1`, `acc2`, `prod3`, `o_c_wr_*` |

---

## 7. Bản đồ Directed Testcases & Mức độ bao phủ

| TC ID | Nhóm & Corner case chính | Điều kiện PASS |
|---|---|---|
| `TC_VPU_001` | `F1`, `F2`, `F3` — Async `rst_n` (kiểm trước posedge khi pipeline đầy), `i_soft_clr` khi rảnh / đang có 1..3 phần tử / đầy 4 tầng (trùng `o_c_wr_en = 1` và `i_row_valid = 1`), phục hồi sạch | `o_c_wr_en` về 0 tức thì khi async reset; `i_soft_clr` hủy toàn bộ V1..V3 và input cùng chu kỳ, giữ ghi đang ở V4, phục hồi đúng `LAT = 4` |
| `TC_VPU_002` | `B3`, `C1`, `C2` — Ví dụ chuẩn mục 6.1 (`M=2, N=8, K=4`, bảng 6-3 spec) cho cả `POST_EN = 1` và `POST_EN = 0` + kiểm chính xác timing Hình 6-1 và đường tổ hợp `o_bias_rd_*` vs thanh ghi `o_c_wr_*` | Mọi byte/word khớp cứng `0x000B000B`, `0x0100191B`, `0x0001000F`, `0x01004D00` (INT8) và 16 word INT32; mọi mốc chu kỳ `D`, `D+1`, `D+4` đúng 0 sai số |
| `TC_VPU_003` | `B1`, `D3` — Chế độ Bypass (`POST_EN = 0`): biên INT32 (`-2^31`, `2^31-1`, `0`, `-1`, mẫu bit xen kẽ), `i_relu_en ∈ {0,1}`, `i_bias_rd_data` độc/rác, ma trận đầy đủ `32×32` | `o_bias_rd_en == 0` mọi chu kỳ, `o_c_wr_fmt == 0`, 1024 word INT32 khớp tuyệt đối không bị ảnh hưởng bởi bias/M0/sh/relu |
| `TC_VPU_004` | `A1`, `A2`, `A6` — Số học cực trị D-27: `acc = M0 = -2^31` (`sh = 0..31`), `acc = -2^31, M0 = 2^31-1`, wrap 32-bit của `C + bias` ở mọi biên tràn dương/âm, đảo dấu với `M0 < 0` và `M0 = 0, ±1` | Khớp từng bit với công thức chuẩn (đặc biệt `acc = M0 = -2^31, sh = 0 → Y = +127`); 0 lỗi |
| `TC_VPU_005` | `A3` — Làm tròn nửa lên về $+\infty$ (Half-Up Rounding): mọi điểm đúng nửa `prod = ±(2q+1)·2^(30+sh)` và các điểm sát biên `prod ± 1` cho cả số dương, số âm, `-0.5 → 0`, `+0.5 → +1`, biên `±127.5 / -128.5` | Khớp từng bit công thức `(prod + 2^(30+sh)) >>> (31+sh)` trên mọi điểm nửa và lân cận |
| `TC_VPU_006` | `A4`, `A5` — Quét toàn bộ 32 mức dịch `sh = 0 .. 31` × `RELU_EN ∈ {0, 1}` × biên kẹp `y ∈ {-130..-127, -2..2, 126..129}` và các mức `M0` biên | Đạt 100% coverage 32/32 giá trị `sh`, bão hòa dương/âm, ReLU = 0/1; 0 lỗi |
| `TC_VPU_007` | `D1`, `D2`, `D4` — Đủ 8 giá trị mask hợp lệ (`8'h01..8'hFF`), đủ 4 cột `j0 ∈ {0,8,16,24}`, hàng `0..31`, cách ly lane bị mask (giá trị độc/cực trị trên lane mask=0) và ma trận biên `(1×4, 7×12, 9×20, 20×12, 31×28, 32×32)` | Mọi lane hợp lệ đúng 100%, sentinel ngoài mask/biên giữ nguyên, `o_c_wr_data[255:64] == 0` khi INT8 |
| `TC_VPU_008` | `C3`, `C4` — Thông lượng đỉnh 1 đoạn/chu kỳ (128 đoạn liên tiếp không gap), mẫu có gap ngẫu nhiên/xen kẽ (1-0-1-0, gap 1..5), và lịch xả chuẩn Systolic Array bảng 6-2: `(32,32,32)`, `(20,12,8)`, `(8,8,4)`, `(2,8,4)` | Mọi mốc ghi đúng `D + 4`, pipeline rỗng hoàn toàn tại `pe_done = D_last + 5` (tương đương `AS-07`), C SRAM khớp 100% |
| `TC_VPU_009` | `E1`, `E2` — Chuỗi job liên tiếp đổi chế độ (`POST=1/RELU=1 → POST=0 → POST=1/RELU=0 → POST=1/RELU=1`), đổi cấu hình ngay chu kỳ sớm nhất `D_last + 5`, thay bảng bias & `M0/sh` sau bão hòa nặng | `AS-04` đạt 100%, không rò trạng thái giữa các job, dữ liệu mọi job khớp 100% |
| `TC_VPU_010` | `A1..A6`, `B1..B2`, `D1..D4`, `F2` — Stress tổng hợp: hàng nghìn vector ngẫu nhiên nội bộ SV (seeded theo `+SEED`) kết hợp xen kẽ `i_soft_clr` và chuyển chế độ | 0 lỗi SVA, 0 lỗi scoreboard, hit đủ toàn bộ bin coverage |
| `random_s101..s103` | Mục 5 — Random có ràng buộc do Python sinh (`model/gen/gen_vpu_tc.py`, độc lập với `gemm_vpu_model.py`), chạy qua nhiều `SEEDS` (`1,7,13`) | 0 lỗi SVA, 0 lỗi scoreboard trên mọi `data_seed × sim_seed` |
| Elaboration check | `G1`, `G2` — Negative compile test `P = 4` và `MUL_STAGES = 2` | Verilator từ chối lúc elaboration (`rc = 1`) |

---

## 8. Trạng thái hoàn thiện môi trường

- [x] RTL đầy đủ theo spec: `src/rtl/vpu/gemm_vpu_requant.sv`, `gemm_vpu_lane.sv`, `gemm_vpu.sv`, `vpu.f` (kèm SVA nội bộ `AS-01..AS-06` dưới `` `ifdef SIM ``).
- [x] Xác nhận `make lint` = 0 cảnh báo và elaboration check âm chặn `P = 4` (`rc = 1`) và `MUL_STAGES = 2` (`rc = 1`).
- [x] Module SVA black-box độc lập `src/tb/unit/vpu/sva/vpu_sva_checker.sv` (`AS-01..AS-06`, `BB-01..BB-07`, `cover property` & bộ đếm coverage).
- [x] Đủ 10 directed TC (`TC_VPU_001`..`TC_VPU_010`) PASS (10/10 trong `vpu/pat.list`) + generator `model/gen/gen_vpu_tc.py` độc lập với `gemm_vpu_model.py` + `random_s101..s103` × `SEEDS=1,7,13` PASS (9/9 trong `vpu/random.list`).
