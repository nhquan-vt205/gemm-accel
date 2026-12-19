# Verification Plan — `gemm_register_file`

## 1. Phạm vi và nguồn đặc tả

- **DUT**: `gemm_register_file` (tham số `P = 8`). Module con: `gemm_axil_slave`, `gemm_rf_regs`, `gemm_rf_perf`,
  được kiểm gián tiếp qua port của DUT bằng **một** harness `tb_gemm_register_file`.
- **Nguồn đặc tả duy nhất**: `docs/modules/register_file/latex/main.tex` (baseline v1.0). Giá trị mong đợi trong
  TB/TC lấy từ spec; không dùng `model/gemm_regfile_model.py` làm golden.
- **Golden độc lập với RTL**: offset và giá trị mong đợi trong TB viết theo bảng thanh ghi của spec, không lấy từ
  `gemm_pkg` (RTL dùng `gemm_pkg`). Nếu `gemm_pkg` sai, RTL và TB khác nhau và test báo lỗi.
- **Ranh giới**: Register File chỉ là slave AXI4-Lite và kho trạng thái. Hành vi thật của Main FSM ở đây là FSM giả
  do TB lái: mỗi xung dài đúng 1 chu kỳ; chỉ phát done/err khi đang bận (AS-06, D-23).

## 2. Cấu trúc testbench

Theo cùng khuôn với `tb_gemm_vpu` / `tb_gemm_dma_engine`:

```
src/tb/unit/register_file/
├── tb_gemm_register_file.sv   top: tín hiệu, DUT, clock, include, main, watchdog, WAVES
├── tb_gemm_register_file.f
├── env/rf_tb_types.svh        trạng thái TB, PRNG, log_check/check_eq32/check_eq_int/proto_fail, bản đồ thanh ghi
├── env/rf_tb_model.svh        mô hình PERF suy từ port
├── bfm/rf_tb_axil_bfm.svh     AXI4-Lite master BFM
├── sva/rf_sva_checker.sv      module checker black-box (chỉ nối port)
├── sva/rf_sva_trackers.svh    busy_flag / word đang đọc tái tạo từ port, coverage
├── sva/rf_sva_rules.svh       AS-01..AS-10, BB-01..BB-06, cover property
├── api/rf_tb_driver.svh       reset, FSM giả, API AXI
└── api/rf_tb_scoreboard.svh   đọc-và-so, WB-01/WB-02, FIN-01
```

- **AXI4-Lite master BFM**: mỗi kênh (AW, W, B, AR, R) có một hàng đợi lệnh. BFM lái valid/ready/payload ở cạnh
  xuống và ghi nhận bắt tay ở cạnh lên. Lệnh AW/W/AR `{dly}`: trống `dly` chu kỳ rồi giữ valid đến khi bắt tay.
  Lệnh B/R `{stall, pre}`: `pre = 1` thì ready lên trước valid; `pre = 0` thì chờ valid, giữ ready = 0 thêm `stall`
  chu kỳ. API (`send_aw`, `send_w`, `recv_b`, `send_ar`, `recv_r`, `send_aw_w`, `axi_write`, `axi_read`, `wr32`,
  `rd_is`) chỉ đẩy lệnh rồi chờ bộ đếm "đã xong"; muốn chạy nhiều kênh song song thì đẩy lệnh bằng `axil_push_*`
  rồi `axil_wait_all()`.
- **Không dùng `fork`/`join`** trong TB và TC. Lý do: trên Verilator 5.020 `--timing` (đã thử với GCC 11.4 và GCC
  13.3), một `fork…join` nằm trong vòng lặp không được unroll làm mô phỏng crash (SIGILL/SIGSEGV) hoặc treo, kể cả
  module 7 dòng `for (...) fork #10; #10; join` không dùng file nào của dự án (mục 7.2). BFM hàng đợi tránh hẳn lỗi này.
- **Mô hình PERF suy từ port**: đếm lại TOTAL/LOAD/COMPUTE/STORE chỉ từ `o_start_pulse`, `i_soft_clr`,
  `i_done_pulse`, `i_err_pulse`, `i_perf_*`; dùng để đối chiếu khi bộ đếm đã ngừng.
- **Bão hòa PERF**: nạp giá trị gần đầy bằng `force` lên `dut.u_perf.cnt_*` (spec: "ép tín hiệu trong mô phỏng").

## 3. Assertion & checker

Hai lớp, giống VPU/DMA:

1. **SVA trong RTL** (white-box, bọc `` `ifdef SIM ``; Makefile luôn truyền `+define+SIM` khi mô phỏng, `make lint`
   thì không). Báo `$error("TEST FAILED: [gemm_register_file AS-xx] ...")`. Vẫn còn hiệu lực khi ghép vào top.
2. **Checker black-box** `sva/rf_sva_checker.sv`: chỉ nối port, viết lại các AS quan sát được từ port cùng luật BB.
   Lỗi gọi `sva_fail()` (tránh lỗi V3Localize của Verilator 5.020 khi gán biến trong `else` của assertion), cộng vào
   `errors` khi kết thúc. Tắt khi đang reset (`chk_en = proto_chk_en`).

### 3.1. Assertion bắt buộc của spec (`AS-01` .. `AS-10`)

| Mã | Khẳng định | RTL (white-box) | Checker (black-box) |
|---|---|---|---|
| AS-01 | `bvalid ∧ ¬bready` → `bvalid` ở chu kỳ sau | `gemm_axil_slave` | như RTL |
| AS-02 | `rvalid ∧ ¬rready` → `rvalid` chu kỳ sau và `rdata` không đổi | `gemm_axil_slave` | như RTL |
| AS-03 | `o_start_pulse` → không bận ở chu kỳ trước | `gemm_rf_regs` (`busy_flag`) | `busy_flag` tái tạo từ port |
| AS-04 | Tối đa một trong STATUS[0], STATUS[1], STATUS[2] | `gemm_rf_regs` (mọi chu kỳ) | trên mỗi lần đọc STATUS |
| AS-05 | `busy ∧ $past(busy)` → `$stable(o_cfg_desc_ptr)` (*) | `gemm_rf_regs` | `busy_flag` tái tạo từ port |
| AS-06 | `i_done_pulse ∨ i_err_pulse` → đang bận (giả thiết về FSM) | `gemm_rf_regs` | kiểm stimulus của TB |
| D-23 | `i_done_pulse` và `i_err_pulse` không cùng chu kỳ (giả thiết về FSM) | `gemm_rf_regs` | — |
| AS-07 | `bresp = OKAY` khi `bvalid`; `rresp = OKAY` khi `rvalid` | `gemm_axil_slave` | như RTL |
| AS-08 | Không đồng thời `o_start_pulse` và `o_soft_req` | `gemm_rf_regs` | như RTL |
| AS-09 | STATUS[7:4] ≤ 4; STATUS[7:4] ≠ 0 → STATUS[2] = 1 | `gemm_rf_regs` (mọi chu kỳ) | trên mỗi lần đọc STATUS |
| AS-10 | Đọc CTRL, vùng dự trữ, offset ngoài bản đồ trả `rdata = 0` | `gemm_register_file` | word đang đọc tái tạo từ port |

(*) Spec ghi "busy_flag → stable(o_cfg_desc_ptr)". Viết nguyên văn thành SVA sẽ báo sai ở mỗi lần START: ở cạnh chấp
nhận, `busy_flag` lên 1 và bản chụp đổi cùng lúc, nên ở chu kỳ ngay sau `busy_flag = 1` mà `$stable` so với giá trị
trước khi chụp. Điều kiện `$past(busy)` giữ đúng ý spec: bản chụp không đổi trong suốt tác vụ. Cần báo nhóm sửa câu
chữ trong spec.

### 3.2. Luật black-box bổ sung (`BB-01` .. `BB-06`)

| Mã | Khẳng định | Nguồn trong spec |
|---|---|---|
| BB-01 | `bvalid` → `awready = wready = 0` (tối đa một lệnh ghi đang xử lý) | Giao diện AXI4-Lite |
| BB-02 | `rvalid` → `arready = 0` (tối đa một lệnh đọc đang xử lý) | Giao diện AXI4-Lite |
| BB-03 | Không X/Z trên output sau reset | Reset |
| BB-04 | `o_start_pulse`, `o_soft_req` là xung đúng 1 chu kỳ | Bảng port |
| BB-05 | `o_start_pulse` → chu kỳ trước không `i_soft_busy`, không `i_soft_clr`, không `o_soft_req` | Điều kiện chấp nhận START |
| BB-06 | `o_start_pulse ∨ o_soft_req` → `bvalid` cùng chu kỳ | Timing |

### 3.3. Luật trong scoreboard

| Mã | Khẳng định |
|---|---|
| WB-01 | `wr_fire` dài 1 chu kỳ; `bvalid` lên ngay chu kỳ kế (white-box: giao diện `gemm_axil_slave` → `gemm_rf_regs`) |
| WB-02 | Mỗi `wr_fire` mang đúng một lệnh ghi đã gửi: addr [11:2], data, strobe, theo thứ tự (white-box) |
| FIN-01 | Cuối test: không còn lệnh ghi chờ; số `wr_fire` = số B nhận + số B bị reset xóa |

### 3.4. Coverage

Bộ đếm trong checker in ra dòng `[COV]` cuối mỗi test: số lệnh ghi/đọc; thứ tự AW/W (AW trước, W trước, cùng cạnh);
số chu kỳ B/R bị chặn; số START, soft_req, done, err; soft_clr khi rảnh/khi bận; STATUS đọc thấy BUSY/DONE/ERROR; số
lần đọc word trả 0. Thêm `cover property` cho các tình huống tương ứng.

## 4. Testcase

Địa chỉ đầy đủ là cơ sở `0x6000_0000` + offset.

| TC ID | Checklist | Pass condition |
|---|---|---|
| TC_RF_001 | Giá trị sau reset của mọi thanh ghi; reset bất đồng bộ giữa lúc bận; reset khi B đang treo; reset khi AW đã nhận chưa có W | Tất cả đọc đúng giá trị reset (`HW_CONFIG` = 0x1100_2008, còn lại 0); output về 0 ngay không cần clock; AW cũ bị xóa nên chỉ gửi W không có `wr_fire` |
| TC_RF_002 | `DESC_PTR` RW 32 bit; 16 mẫu byte strobe | Đọc lại đúng từng byte; bit [5:0] giữ nguyên; không phát xung, không đổi `o_cfg_desc_ptr` |
| TC_RF_003 | Ghi vào RO (`STATUS`, `HW_CONFIG`, `PERF_*`, `ERR_DESC_ADDR`, `DESC_DONE_CNT`), vùng dự trữ, offset ngoài bản đồ | Phản hồi OKAY, không đổi giá trị nào, không có xung start/soft; dự trữ và CTRL đọc 0 |
| TC_RF_004 | START khi rảnh; thời điểm; đổi `DESC_PTR` khi bận; START lần hai | Chu kỳ `bvalid` lên 1: `o_start_pulse` = 1 (đúng 1 chu kỳ), `o_cfg_desc_ptr` = DESC_PTR, STATUS = BUSY; bản chụp không đổi khi ghi `DESC_PTR` lúc bận; lần START sau lấy giá trị mới |
| TC_RF_005 | START khi bận; START khi `i_soft_busy = 1` | Không xung, không lỗi, không đổi gì; DONE cũ còn khi `soft_busy` hạ |
| TC_RF_006 | Giải mã CTRL: SOFT_RESET; cả hai bit; `wstrb[0] = 0`; bit dự trữ; `wstrb = 0001`; SOFT_RESET khi bận | Chỉ `o_soft_req` khi có bit 1 (thắng START); không tác dụng khi `wstrb[0] = 0` hoặc chỉ bit dự trữ; `DESC_PTR` và `o_cfg_desc_ptr` giữ qua soft reset |
| TC_RF_007 | DONE: sticky, `DESC_DONE_CNT`, PERF giữ sau khi xong, START mới xóa DONE | STATUS = 0x1; không đổi khi đọc lại; PERF không đếm khi rảnh |
| TC_RF_008 | ERROR với `ERR_CODE` 1 … 4: sticky, `ERR_DESC_ADDR`/`DESC_DONE_CNT`, START mới xóa | STATUS = {code, ERROR}; START mới đưa về BUSY với `ERR_CODE` = 0 |
| TC_RF_009 | `i_soft_busy` che STATUS; `i_soft_clr` xóa trạng thái và PERF; ưu tiên `soft_clr` > done, `soft_clr` > START | STATUS đọc 0x2 khi `soft_busy`; sau `soft_clr` STATUS và PERF = 0, `DESC_PTR` và bản chụp giữ; START trùng `soft_clr` không được chấp nhận |
| TC_RF_010 | PERF đếm theo lịch pha; giữ khi rảnh; START mới xóa; đối chiếu model suy từ port | TOTAL = 14, LOAD = 5, COMPUTE = 6, STORE = 2 cho lịch đã định; không đếm chu kỳ chấp nhận |
| TC_RF_011 | PERF bão hòa (nạp gần đầy bằng `force`) | TOTAL, LOAD, COMPUTE giữ 0xFFFF_FFFF, STORE đếm tiếp bình thường; giữ sau khi xong; START mới về 0 |
| TC_RF_012 | Đọc và ghi cùng chu kỳ (bắt tay AR trùng cạnh của `wr_fire`) cho `DESC_PTR` và cho `STATUS` với START | Đọc trả giá trị trước lệnh ghi; lần đọc sau thấy giá trị mới / BUSY |
| TC_RF_013 | AW và W lệch nhau 0 … 3 chu kỳ theo cả hai thứ tự (16 tổ hợp) | `wr_fire` đúng 1 chu kỳ sau bắt tay muộn; đọc lại đúng |
| TC_RF_014 | B backpressure: `bready = 0` 5 chu kỳ khi lệnh ghi thứ hai đã valid | `bvalid` giữ, `awready = wready = 0`; lệnh 2 được nhận đúng 1 chu kỳ sau B của lệnh 1; không mất lệnh |
| TC_RF_015 | R backpressure; ghi đè thanh ghi đang chờ đọc | `rvalid`, `rdata` giữ nguyên, `arready = 0`; R nhận được là giá trị cũ |
| TC_RF_016 | Thông lượng liên tục, `bready = rready = 1` | Ghi 3 chu kỳ / lệnh, đọc 2 chu kỳ / lệnh (spec Timing, D-20) |
| TC_RF_017 | Chỉ giải mã `addr[11:2]`: bit [31:12] và [1:0] bị bỏ qua cho CTRL, STATUS, `HW_CONFIG`, `DESC_PTR` | Mọi dạng địa chỉ cùng [11:2] truy cập cùng word |
| TC_RF_018 | Ngẫu nhiên theo `SEED`: 150 thao tác ghi `DESC_PTR`, ghi CTRL, đọc, sự kiện FSM (pha, done, err, soft reset), đổi cổng vào, nghỉ | Mọi lần đọc khớp mô hình mức giao dịch (PERF khớp model khi rảnh); checker không báo lỗi |

## 5. Chạy

Môi trường chuẩn của dự án: Ubuntu 24.04, Verilator 5.020, GCC 13 (xem README).

```bash
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/TC_RF_004
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/TC_RF_004 WAVES=1   # waves.fst
make regress SIM=verilator LIST=register_file/pat
make regress SIM=verilator LIST=register_file/pat SEEDS=1,2,3   # TC_RF_018 đổi stimulus theo SEED
make lint   # toàn bộ RTL qua top
```

## 6. Ngoài phạm vi

- Hành vi thật của Main FSM (done/err/soft_busy/soft_clr, `ERR_DESC_ADDR`, `DESC_DONE_CNT`): ở đây chỉ có FSM giả;
  tích hợp thuộc `integ`/`top`.
- Căn lề 64 byte của `DESC_PTR` do Main FSM kiểm (Register File chỉ lưu).

## 7. Trạng thái

Kết quả ngày 19/12/2026, Verilator 5.020 (`--binary --timing --assert`), GCC 11.4, WSL Ubuntu 22.04. Chưa chạy trên
môi trường chuẩn (Ubuntu 24.04, GCC 13) và chưa chạy Questa.

- `make lint`: OK. Lint riêng `gemm_register_file` `-Wall`, có và không có `+define+SIM`: 0 warning.
- `make regress SIM=verilator LIST=register_file/pat SEEDS=1,2,3,4,5`: **90/90 PASS**.
- Coverage TC_RF_018 (seed 1..5): mỗi seed 11–17 START, 5–12 done, 3–5 err, có lần đọc STATUS thấy BUSY/DONE/ERROR,
  B/R bị chặn 68–92 / 49–75 chu kỳ, đủ ba thứ tự AW/W.

### 7.1. Kiểm thử đột biến (mutation)

Cài lỗi cố ý vào RTL (bản sao, không đổi repo), **tắt toàn bộ SVA trong RTL**, chạy TC đích và TC_RF_018 (seed 1).
Test phải FAIL thì TB mới được coi là bắt được lỗi.

| Mã | Lỗi cài vào | TC đích | TC_RF_018 | Bắt bởi |
|---|---|---|---|---|
| M01 | Chấp nhận START khi đang bận | FAIL | FAIL | AS-03 (checker) |
| M02 | START thắng SOFT_RESET | FAIL | FAIL | AS-08 (checker) |
| M03 | DESC_PTR bỏ qua wstrb | FAIL | FAIL | đọc lại DESC_PTR |
| M04 | Chấp nhận START dù có `i_soft_clr` | FAIL | PASS | BB-05 (checker) |
| M05 | Đảo bit BUSY/DONE trong STATUS | FAIL | FAIL | đọc STATUS |
| M06 | CTRL bỏ qua `wstrb[0]` | FAIL | PASS | đếm `o_soft_req` |
| M07 | Giải mã CTRL chỉ theo addr[5:2] | FAIL | PASS | đếm `o_soft_req` |
| M08 | Word dự trữ đọc ra DESC_PTR | FAIL | FAIL | AS-10 (checker) |
| M09 | PERF_TOTAL tràn về 0 thay vì bão hòa | FAIL | PASS | đọc PERF |
| M10 | START không xóa PERF | FAIL | FAIL | đọc PERF |
| M11 | `bvalid` hạ khi chưa có `bready` | FAIL | FAIL | TC_RF_014 / AS-01 |
| M12 | Nhận AR khi R đang treo | FAIL | FAIL | TC_RF_015 / BB-02 |
| M13 | Nhận AW khi B đang treo | FAIL | FAIL | BB-01 (checker) |
| M14 | DONE không xóa BUSY | FAIL | FAIL | AS-04 (checker) |

14/14 lỗi bị TC đích bắt; TC_RF_018 một mình bắt 10/14. Bốn lỗi TC_RF_018 không bắt cần tình huống mà stimulus ngẫu
nhiên không tạo ra (soft_clr trùng cạnh `wr_fire`, ghi địa chỉ dự trữ, PERF gần 2^32) hoặc hiếm gặp với 150 thao tác
(CTRL với `wstrb[0] = 0`); các TC hướng đích tương ứng đã phủ.

### 7.2. Ghi chú môi trường

Verilator 5.020 `--timing` crash (SIGILL/SIGSEGV) hoặc treo khi một `fork…join` nằm trong vòng lặp không được unroll.
Tái hiện được bằng module độc lập 7 dòng `for (int n = 0; n < 150; n++) fork #10; #10; join` trên cả GCC 11.4 (Ubuntu
22.04) lẫn GCC 13.3 (Ubuntu 24.04, môi trường chuẩn), nên đây là lỗi của Verilator 5.020, không phải của compiler.
TB register file không dùng `fork` nên không bị ảnh hưởng; TB của khối khác có `fork` trong vòng lặp cần kiểm lại.
