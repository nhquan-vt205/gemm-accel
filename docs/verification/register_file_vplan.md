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
├── api/rf_tb_scoreboard.svh   đọc-và-so, PERF@AR, WB-01/WB-02, FIN-01
├── default_tc/tc.sv           bộ đọc stim.txt do Python sinh (TC random_sNNN không có tc.sv riêng)
└── rf.gtkw                    preset GTKWave: AXI4-Lite, wr_fire, control/status, PERF
```

- **AXI4-Lite master BFM**: mỗi kênh (AW, W, B, AR, R) có một hàng đợi lệnh. BFM lái valid/ready/payload ở cạnh
  xuống và ghi nhận bắt tay ở cạnh lên. Lệnh AW/W/AR `{dly}`: trống `dly` chu kỳ rồi giữ valid đến khi bắt tay.
  Lệnh B/R `{stall, pre}`: `pre = 1` thì ready lên trước valid; `pre = 0` thì chờ valid, giữ ready = 0 thêm `stall`
  chu kỳ. API (`send_aw`, `send_w`, `recv_b`, `send_ar`, `recv_r`, `send_aw_w`, `axi_write`, `axi_read`, `wr32`,
  `rd_is`) chỉ đẩy lệnh rồi chờ bộ đếm "đã xong"; muốn chạy nhiều kênh song song thì đẩy lệnh bằng `axil_push_*`
  rồi `axil_wait_all()`.
- **Không dùng `fork`/`join`** trong TB và TC. Lý do: trên Verilator 5.020 `--timing` (đã thử với GCC 11.4 và GCC
  13.3), một `fork…join` nằm trong vòng lặp không được unroll làm mô phỏng crash (SIGILL/SIGSEGV) hoặc treo, kể cả
  module 7 dòng `for (...) fork #10; #10; join` không dùng file nào của dự án (mục 8.3). BFM hàng đợi tránh hẳn lỗi này.
- **Mô hình PERF suy từ port**: đếm lại TOTAL/LOAD/COMPUTE/STORE chỉ từ `o_start_pulse`, `i_soft_clr`,
  `i_done_pulse`, `i_err_pulse`, `i_perf_*`; chụp giá trị tại cạnh bắt tay AR trước khi tăng hoặc xóa đồng bộ.
  Khi `o_start_pulse` đang ở mức 1, START đã được chấp nhận ở cạnh trước nên giá trị đầu chu kỳ là 0.
  Scoreboard giữ bản chụp qua backpressure và soft clear, so sánh khi R bắt tay. Reset phần cứng hủy lần đọc.
- **Bão hòa PERF**: nạp giá trị gần đầy bằng `force` lên `dut.u_perf.cnt_*` (spec: "ép tín hiệu trong mô phỏng").

## 3. Assertion & checker

Testbench kiểm tra các thuộc tính ở hai cấp.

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
| BB-03 | Không X/Z trên output sau reset (cần mô phỏng bốn trạng thái để đánh giá đầy đủ) | Reset |
| BB-04 | `o_start_pulse`, `o_soft_req` là xung đúng 1 chu kỳ | Bảng port |
| BB-05 | `o_start_pulse` → chu kỳ trước không `i_soft_busy`, không `i_soft_clr`, không `o_soft_req` | Điều kiện chấp nhận START |
| BB-06 | `o_start_pulse ∨ o_soft_req` → `bvalid` cùng chu kỳ | Timing |

### 3.3. Luật trong scoreboard

| Mã | Khẳng định |
|---|---|
| WB-01 | `wr_fire` dài 1 chu kỳ; `bvalid` lên ngay chu kỳ kế (white-box: giao diện `gemm_axil_slave` → `gemm_rf_regs`) |
| WB-02 | Mỗi `wr_fire` mang đúng một lệnh ghi đã gửi: addr [11:2], data, strobe, theo thứ tự (white-box) |
| PERF@AR | Với cả bốn thanh ghi PERF, dữ liệu tại R bằng giá trị mô hình chụp tại AR và RRESP là OKAY. Cuối ca không còn lần đọc PERF chờ phản hồi. |
| FIN-01 | Cuối test: không còn lệnh ghi chờ; số `wr_fire` = số B nhận + số B bị reset xóa |

### 3.4. Coverage

Dòng `[COV]` ghi số lần bắt tay B/R, thứ tự AW/W, số chu kỳ chặn B/R, lệnh START và SOFT_RESET,
các xung kết thúc, trạng thái khi xóa mềm, các cờ đọc qua STATUS và số lần đọc địa chỉ luôn trả 0.

Checker chỉ phân loại một lệnh ghi khi đã nhận đủ địa chỉ và dữ liệu. Nếu AW và W lệch nhau, checker ghi nhớ
kênh đã bắt tay cho đến khi kênh kia bắt tay. Reset xóa trạng thái chờ và giữ nguyên các bộ đếm tích lũy.
Hai thuộc tính `c_aw_before_w` và `c_w_before_aw` dùng cùng điều kiện với bộ đếm.

- `TC_RF_013` kiểm tra trực tiếp 16 cặp độ trễ. Phải có 6 lần AW trước, 6 lần W trước và 4 lần cùng cạnh.
- `TC_RF_001` kiểm tra reset giữa AW và W. AW bị hủy không được ghép với W sau reset. Một lệnh khác đã
  nhận đủ AW/W trước khi reset hủy phản hồi B, nên tổng số cặp ở ca này lớn hơn số bắt tay B một đơn vị.
- Khi sai thứ tự, xem `awvalid/awready` và `wvalid/wready` tại cạnh lên, sau đó đối chiếu `wr_fire` và
  `bvalid` với WB-01, WB-02. Khi sai dữ liệu, dùng địa chỉ và giá trị kỳ vọng trong log của scoreboard.

## 4. Testcase

Địa chỉ đầy đủ là cơ sở `0x6000_0000` + offset.

| TC ID | Checklist | Pass condition |
|---|---|---|
| TC_RF_001 | Giá trị sau reset của mọi thanh ghi; reset bất đồng bộ giữa lúc bận; reset khi B hoặc R đang treo, khi chỉ nhận AW hoặc W | Tất cả đọc đúng giá trị reset (`HW_CONFIG` = 0x1100_2008, còn lại 0); BVALID, RVALID và các xung điều khiển về 0 ngay, AW/W lẻ bị hủy, giao dịch kế tiếp dùng dữ liệu mới |
| TC_RF_002 | `DESC_PTR` RW 32 bit; 16 mẫu byte strobe | Đọc lại đúng từng byte; bit [5:0] giữ nguyên; không phát xung, không đổi `o_cfg_desc_ptr` |
| TC_RF_003 | Ghi vào RO (`STATUS`, `HW_CONFIG`, `PERF_*`, `ERR_DESC_ADDR`, `DESC_DONE_CNT`), vùng dự trữ, offset ngoài bản đồ | Phản hồi OKAY, không đổi giá trị nào, không có xung start/soft; dự trữ và CTRL đọc 0 |
| TC_RF_004 | START khi rảnh; thời điểm; đổi `DESC_PTR` khi bận; START lần hai | Chu kỳ `bvalid` lên 1: `o_start_pulse` = 1 (đúng 1 chu kỳ), `o_cfg_desc_ptr` = DESC_PTR, STATUS = BUSY; bản chụp không đổi khi ghi `DESC_PTR` lúc bận; lần START sau lấy giá trị mới |
| TC_RF_005 | START khi bận; START khi `i_soft_busy = 1` | Không xung, không lỗi, không đổi gì; DONE cũ còn khi `soft_busy` hạ |
| TC_RF_006 | Giải mã CTRL: SOFT_RESET; cả hai bit; `wstrb[0] = 0`; bit dự trữ; `wstrb = 0001`; SOFT_RESET khi bận | Chỉ `o_soft_req` khi có bit 1 (thắng START); không tác dụng khi `wstrb[0] = 0` hoặc chỉ bit dự trữ; `DESC_PTR` và `o_cfg_desc_ptr` giữ qua soft reset |
| TC_RF_007 | DONE: sticky, `DESC_DONE_CNT`, PERF giữ sau khi xong, START mới xóa DONE | STATUS = 0x1; không đổi khi đọc lại; PERF không đếm khi rảnh |
| TC_RF_008 | ERROR với `ERR_CODE` 1 … 4: sticky, `ERR_DESC_ADDR`/`DESC_DONE_CNT`, START mới xóa | STATUS = {code, ERROR}; START mới đưa về BUSY với `ERR_CODE` = 0 |
| TC_RF_009 | `i_soft_busy` che STATUS; `i_soft_clr` xóa trạng thái và PERF; ưu tiên `soft_clr` > done, `soft_clr` > START | STATUS đọc 0x2 khi `soft_busy`; sau `soft_clr` STATUS và PERF = 0, `DESC_PTR` và bản chụp giữ; START trùng `soft_clr` không được chấp nhận |
| TC_RF_010 | PERF đếm theo lịch pha; giữ khi rảnh; START mới xóa; đọc khi BUSY với AR trễ 2 chu kỳ và R bị chặn 5 chu kỳ | Lịch đầu cho TOTAL/LOAD/COMPUTE/STORE = 14/5/6/2. Bốn lần đọc khi BUSY lần lượt trả 6/14/22/29. AR trùng soft clear trả 40, lần đọc sau trả 0 |
| TC_RF_011 | PERF bão hòa (nạp gần đầy bằng `force`) | TOTAL, LOAD, COMPUTE giữ 0xFFFF_FFFF, STORE đếm tiếp bình thường; giữ sau khi xong; START mới về 0 |
| TC_RF_012 | Đọc và ghi cùng chu kỳ (bắt tay AR trùng cạnh của `wr_fire`) cho `DESC_PTR`, `STATUS` và `PERF_TOTAL`. Đọc TOTAL trùng B của START | AR trùng `wr_fire` trả giá trị cũ. AR trùng xung START trả TOTAL = 0 trước lần tăng đầu tiên |
| TC_RF_013 | AW và W lệch nhau 0 … 3 chu kỳ theo cả hai thứ tự (16 tổ hợp) | `wr_fire` đúng 1 chu kỳ sau bắt tay muộn; đọc lại đúng |
| TC_RF_014 | B backpressure: `bready = 0` 5 chu kỳ khi lệnh ghi thứ hai đã valid | `bvalid` giữ, `awready = wready = 0`; lệnh 2 được nhận đúng 1 chu kỳ sau B của lệnh 1; không mất lệnh |
| TC_RF_015 | R backpressure; ghi đè thanh ghi đang chờ đọc | `rvalid`, `rdata` giữ nguyên, `arready = 0`; R nhận được là giá trị cũ |
| TC_RF_016 | Thông lượng liên tục, `bready = rready = 1` | Ghi 3 chu kỳ / lệnh, đọc 2 chu kỳ / lệnh (spec Timing, D-20) |
| TC_RF_017 | Chỉ giải mã `addr[11:2]`: bit [31:12] và [1:0] bị bỏ qua cho CTRL, STATUS, `HW_CONFIG`, `DESC_PTR` | Mọi dạng địa chỉ cùng [11:2] truy cập cùng word |
| TC_RF_018 | Ngẫu nhiên theo `SEED`: 150 thao tác ghi `DESC_PTR`, ghi CTRL, đọc, sự kiện FSM (pha, done, err, soft reset), đổi cổng vào, nghỉ | Mọi lần đọc khớp mô hình mức giao dịch (PERF khớp bản chụp tại AR); checker không báo lỗi |
| random_s101 … s103 | Stimulus do `model/gen/gen_register_file_tc.py` sinh (mục 5), chạy bằng `default_tc/tc.sv` | Như TC_RF_018, thêm: số `o_start_pulse`/`o_soft_req` đúng bằng số START được chấp nhận / SOFT_RESET; `o_cfg_desc_ptr` đúng sau mọi lệnh ghi; bản chụp và hai xung điều khiển về 0 ngay khi reset bất đồng bộ |

## 5. Kế hoạch kiểm thử random có ràng buộc (Python)

Python sinh chuỗi kích thích. Testbench tính giá trị kỳ vọng theo đặc tả
(mô hình mức giao dịch trong `default_tc/tc.sv` và model PERF trong `env/rf_tb_model.svh`).

### 5.1. Hai trục seed

- **Data seed** (`--seed`) quyết định các lệnh, dữ liệu, địa chỉ, chế độ READY sớm và lịch cơ sở trong `stim.txt`.
- **Simulation seed** (`SEED`) điều khiển lịch bắt tay trong `default_tc/tc.sv`. Với `SEED=1`, testbench
  dùng đúng độ trễ trong tệp. Với seed khác, mỗi độ trễ được cộng với một giá trị giả ngẫu nhiên rồi lấy
  phần dư theo 4 cho AW/W/AR hoặc theo 7 cho B/R. Khi READY lên trước VALID, BFM bỏ qua độ trễ B/R.
  Dữ liệu và thứ tự lệnh giữ nguyên. Trong nhóm hướng đích, chỉ `TC_RF_018` sinh lệnh theo `SEED`.

Để sinh lại dữ liệu trong thư mục mới và so sánh với ba ca đã lưu, chạy từ thư mục gốc của dự án.

```bash
out=$(mktemp -d)
python3 model/gen/gen_register_file_tc.py --seed 101 --count 3 --vectors 200 --out "$out"
for tc in random_s101 random_s102 random_s103; do
  diff -ru "src/tc/unit/register_file/$tc" "$out/$tc"
done
```

### 5.2. Định dạng `stim.txt` (format v1) và phân bố

| Lệnh | Tham số | Ý nghĩa / ràng buộc theo spec | Ép biên |
|---|---|---|---|
| `WR_PTR` | data, strb, aw_dly, w_dly, b_stall, b_pre, hi, lo | Ghi `DESC_PTR` | data 30% từ tập biên `{0, FFFF_FFFF, FFFF_FFC0, 3F, AAAA…, 5555…, 8000_0000, 1}`; strb 60% `F`, 25% tập biên, 15% ngẫu nhiên |
| `WR_CTRL` | data, strb, …, sr_cyc, sr_rd | START / SOFT_RESET / cả hai (SOFT_RESET thắng) / 0 / bit dự trữ. SOFT_RESET: FSM giả giữ `i_soft_busy` `sr_cyc` chu kỳ rồi phát `i_soft_clr` | 50% đọc STATUS trong lúc `soft_busy` (phải = 0x2); strb 80% `F`, 20% như `WR_PTR` |
| `WR_RO` | off, hi, data, strb, … | Ghi vào thanh ghi chỉ đọc, word dự trữ, offset ngoài bản đồ | 60% RO, 20% dự trữ, 20% `0x4C … 0xFFC` |
| `RD` | off, hi, lo, ar_dly, r_stall, r_pre | Đọc và so với mô hình (PERF chụp tại AR, so tại R cả khi bận) | 35% STATUS; 15% ngoài bản đồ (phải đọc 0) |
| `PHASE` | ncyc, bits | Lái `i_perf_*` theo từng chu kỳ (cả khi rảnh: không được đếm) | 1 … 10 chu kỳ |
| `DONE` / `ERR` | (code), err_addr, done_cnt | Kết thúc job; chỉ phát khi đang bận (AS-06) | `ERR_CODE` 1 … 4 |
| `PERF_PRE` | 4 giá trị | Nạp PERF gần 2^32 rồi: pha dày, `DONE`, đọc cả 4 PERF khi rảnh | 70% từ `{FFFF_FFFF, …FFFE, …FFF8, …FFF0, …FF00}` |
| `INPUTS` | err_addr, done_cnt | Đổi cổng vào `ERR_DESC_ADDR`, `DESC_DONE_CNT` | |
| `RST` | low_cyc | Reset bất đồng bộ giữa hai giao dịch | |
| `IDLE` | n | Nghỉ | |

Ở lịch cơ sở, mỗi độ trễ AW, W và AR có xác suất 40% bằng 0. Các độ trễ còn lại phân bố đều từ 1 đến 3
chu kỳ. Độ trễ B và R nằm trong khoảng 0 đến 6 chu kỳ. Với các lệnh dùng `pick_hi`, trình sinh chọn 50%
giá trị từ tập `{0x00000, 0x60000, 0xFFFFF}`. Hai bit thấp của địa chỉ thay đổi trong `WR_PTR` và `RD`.
Bộ đọc báo `TEST FAILED` nếu tệp trống, chỉ có chú thích, thiếu tham số bắt buộc hoặc mã `ERR` nằm ngoài 1 … 4.

### 5.3. Kết quả theo seed

Mỗi ca có 200 lần chọn thao tác. Mỗi lần chọn `PERF_PRE` sinh thêm một `PHASE`, một `DONE` và bốn `RD`.
Ba tệp lần lượt có 5, 6 và 3 lần nạp trước, tương ứng 230, 236 và 218 lệnh. Bảng dưới lấy số liệu từ
`[COV]`. Cột ghi và đọc đếm các giao dịch đã hoàn tất, kể cả các lần đọc cuối ca do testbench phát.

| Data seed | SEED | Ghi / đọc | AW trước / W trước / cùng cạnh | Chu kỳ chặn B / R | START / soft_req | done / err | STATUS thấy BUSY / DONE / ERR |
|---|---|---|---|---|---|---|---|
| 101 | 1 | 78 / 84 | 25 / 33 / 20 | 58 / 76 | 24 / 5 | 11 / 9 | 7 / 6 / 5 |
| 101 | 2 | 78 / 84 | 29 / 28 / 21 | 93 / 93 | 24 / 5 | 11 / 9 | 7 / 6 / 5 |
| 101 | 3 | 78 / 84 | 31 / 29 / 18 | 66 / 100 | 24 / 5 | 11 / 9 | 7 / 6 / 5 |
| 102 | 1 | 82 / 89 | 32 / 28 / 22 | 97 / 85 | 21 / 15 | 12 / 2 | 13 / 3 / 2 |
| 102 | 2 | 82 / 89 | 30 / 33 / 19 | 144 / 91 | 21 / 15 | 12 / 2 | 13 / 3 / 2 |
| 102 | 3 | 82 / 89 | 37 / 27 / 18 | 138 / 114 | 21 / 15 | 12 / 2 | 13 / 3 / 2 |
| 103 | 1 | 91 / 81 | 35 / 29 / 27 | 114 / 68 | 20 / 8 | 12 / 3 | 9 / 7 / 5 |
| 103 | 2 | 91 / 81 | 36 / 28 / 27 | 150 / 75 | 20 / 8 | 12 / 3 | 9 / 7 / 5 |
| 103 | 3 | 91 / 81 | 25 / 46 / 20 | 178 / 82 | 20 / 8 | 12 / 3 | 9 / 7 / 5 |

## 6. Chạy

Môi trường chuẩn của dự án: Ubuntu 24.04, Verilator 5.020, GCC 13 (xem README).

```bash
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/TC_RF_004
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/TC_RF_004 WAVES=1   # waves.fst
make regress SIM=verilator LIST=register_file/pat
make regress SIM=verilator LIST=register_file/pat SEEDS=1,2,3,4,5   # TC_RF_018 đổi stimulus theo SEED
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/random_s101     # TC Python, dùng default_tc
make regress SIM=verilator LIST=register_file/random SEEDS=1,2,3
make regress SIM=verilator LIST=smoke    # TC_RF_001/003/004/007
make regress SIM=verilator LIST=unit     # 18 TC directed của register file + các khối khác
gtkwave <đường dẫn>/waves.fst src/tb/unit/register_file/rf.gtkw
make lint   # toàn bộ RTL qua top
```

## 7. Ngoài phạm vi

- Hành vi thật của Main FSM (done/err/soft_busy/soft_clr, `ERR_DESC_ADDR`, `DESC_DONE_CNT`): ở đây chỉ có FSM giả;
  tích hợp thuộc `integ`/`top`.
- Căn lề 64 byte của `DESC_PTR` do Main FSM kiểm (Register File chỉ lưu).

## 8. Trạng thái

Kết quả ngày 19/12/2026, Verilator 5.020 (`--binary --timing --assert`) trên môi trường chuẩn: GCC 13.3,
WSL Ubuntu 24.04 (trước đó cũng đã PASS trên GCC 11.4, Ubuntu 22.04). Chưa chạy Questa.

- `make lint`: OK. Lint riêng `gemm_register_file` `-Wall`, có và không có `+define+SIM`: 0 warning.
- `make regress SIM=verilator LIST=register_file/pat SEEDS=1,2,3,4,5`: **90/90 PASS**.
- `make regress SIM=verilator LIST=register_file/random SEEDS=1,2,3`: **9/9 PASS**.
- Với danh sách kiểm thử tại thời điểm đo, `LIST=unit SEEDS=1,2,3` **141/141 PASS**, `LIST=smoke SEEDS=1,2,3`
  **42/42 PASS**.
- Coverage TC_RF_018 (seed 1..5): mỗi seed 11–17 START, 5–12 done, 3–5 err, cả nhóm có lần đọc STATUS thấy BUSY/DONE/ERROR (seed 2 không đọc thấy DONE),
  B/R bị chặn 68–92 / 49–75 chu kỳ, đủ ba thứ tự AW/W.

### 8.1. Kiểm thử đột biến (mutation)

Cài lỗi cố ý vào RTL (bản sao, không đổi repo), **tắt toàn bộ SVA trong RTL**, chạy TC đích và TC_RF_018 (seed 1).
Test phải FAIL thì TB mới được coi là bắt được lỗi. Chạy `python3 src/sim/scripts/check_rf_mutations.py`
tại thư mục gốc để tái hiện cả bảng này và bảng R1–R4 bên dưới. Lỗi biên dịch hoặc timeout không được tính là phát hiện.

| Mã | Lỗi cài vào | TC đích | TC_RF_018 | Bắt bởi |
|---|---|---|---|---|
| M01 | Chấp nhận START khi đang bận | FAIL | FAIL | AS-03 (checker) |
| M02 | SOFT_RESET không còn chặn START | FAIL | FAIL | AS-08 (checker) |
| M03 | DESC_PTR bỏ qua wstrb | FAIL | FAIL | đọc lại DESC_PTR |
| M04 | Chấp nhận START dù có `i_soft_clr` | FAIL | PASS | BB-05 (checker) |
| M05 | Đảo bit BUSY/DONE trong STATUS | FAIL | FAIL | đọc STATUS |
| M06 | CTRL bỏ qua `wstrb[0]` | FAIL | PASS | đếm `o_soft_req` |
| M07 | Giải mã CTRL chỉ theo addr[5:2] | FAIL | PASS | đếm `o_soft_req` |
| M08 | Nhánh đọc mặc định trả DESC_PTR | FAIL | FAIL | AS-10 (checker) |
| M09 | PERF_TOTAL tràn về 0 thay vì bão hòa | FAIL | PASS | đọc PERF |
| M10 | START không xóa PERF | FAIL | FAIL | đọc PERF |
| M11 | `bvalid` hạ khi chưa có `bready` | FAIL | FAIL | TC_RF_014 / AS-01 |
| M12 | Nhận AR khi R đang treo | FAIL | FAIL | TC_RF_015 / BB-02 |
| M13 | Nhận AW khi B đang treo | FAIL | FAIL | BB-01 (checker) |
| M14 | DONE không xóa BUSY | FAIL | FAIL | AS-04 (checker) |

14/14 lỗi bị TC đích bắt; TC_RF_018 một mình bắt 10/14. Bốn lỗi TC_RF_018 không bắt cần tình huống mà stimulus ngẫu
nhiên không tạo ra (soft_clr trùng cạnh `wr_fire`, ghi địa chỉ dự trữ, PERF gần 2^32) hoặc hiếm gặp với 150 thao tác
(CTRL với `wstrb[0] = 0`); các TC hướng đích tương ứng đã phủ.

Kiểm thử đột biến riêng cho 3 TC random (bật SVA trong RTL, `SEED=1`):

| Mã | Lỗi cài vào | random_s101 … s103 | Bắt bởi |
|---|---|---|---|
| R1 | `ERR_CODE` mất bit 0 | 2/3 FAIL | đọc STATUS |
| R2 | PERF_LOAD không bão hòa | 2/3 FAIL | đọc PERF sau `PERF_PRE` |
| R3 | Chấp nhận START khi đang bận | 2/3 dừng ở assertion | AS-03 |
| R4 | `i_soft_busy` không che STATUS | 3/3 FAIL | đọc STATUS trong lúc `soft_busy` |

R2 lúc đầu lọt cả 3 TC (sau khi nạp gần đầy, START mới xóa PERF trước khi kịp đọc); generator được sửa để sau
`PERF_PRE` luôn có pha dày, `DONE` rồi đọc cả 4 PERF khi rảnh.

### 8.2. Kiểm tra riêng đường đọc PERF khi BUSY

Chạy `python3 src/sim/scripts/check_rf_perf.py` tại thư mục gốc. Script chạy `TC_RF_010` với seed 1 trên RTL
gốc và bốn bản sao tạm, mỗi bản sửa một nhánh mux đọc trong `gemm_rf_regs.sv` để trả `0xDEAD_BEEF` khi
`busy_flag = 1`. RTL gốc phải PASS. Mỗi bản sửa phải báo lỗi `PERF@AR` đúng địa chỉ và đúng cặp giá trị kỳ vọng/thực tế trong bốn lần đọc bị chặn.
Lỗi biên dịch, timeout hoặc một assertion khác dừng mô phỏng đều không được tính là phát hiện thành công.

Kết quả với SVA bật là **4/4 lỗi được phát hiện**. Khi chỉ cài lỗi ở TOTAL, `TC_RF_018` phát hiện ở
seed 4 và 5. Trong ba bộ dữ liệu Python, `random_s101` và `random_s103` phát hiện ở cả ba lịch, còn
`random_s102` không phát hiện. Cần giữ kiểm thử hướng đích để bảo đảm đọc đủ bốn thanh ghi khi BUSY.

Ngoài 99 lượt ở mục 8, chạy thêm 100 seed dữ liệu từ 104 đến 203 với 500 lần chọn thao tác mỗi seed
và seed 204 với 2000 lần chọn. Mỗi tệp chạy với ba seed mô phỏng 1, 2, 3. Cả 303 lượt đều PASS.
Các lượt bổ sung không tính vào bảng coverage 21 lượt trong báo cáo. Tái hiện bằng các lệnh sau ở gốc repo.

```bash
set -e
out=$(mktemp -d)
python3 model/gen/gen_register_file_tc.py --seed 104 --count 100 --vectors 500 --out "$out"
python3 model/gen/gen_register_file_tc.py --seed 204 --vectors 2000 --out "$out"
make comp SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/random_s101
exe=src/sim/out/verilator/tb_gemm_register_file/build_default/obj/Vtb_gemm_register_file
for tc in "$out"/random_s*; do
  for seed in 1 2 3; do
    "$exe" "+TC_DIR=$tc" "+SEED=$seed" > "$tc/run_$seed.log" 2>&1
    grep -q 'TEST PASSED' "$tc/run_$seed.log"
  done
done
```

### 8.3. Ghi chú môi trường

Verilator 5.020 `--timing` crash (SIGILL/SIGSEGV) hoặc treo khi một `fork…join` nằm trong vòng lặp không được unroll.
Tái hiện được bằng module độc lập 7 dòng `for (int n = 0; n < 150; n++) fork #10; #10; join` trên cả GCC 11.4 (Ubuntu
22.04) lẫn GCC 13.3 (Ubuntu 24.04, môi trường chuẩn), nên đây là lỗi của Verilator 5.020, không phải của compiler.
Testbench dùng các hàng đợi độc lập cho từng kênh AXI4-Lite để tránh trường hợp này.

Môi trường Ubuntu 24.04 cần thêm gói `zlib1g-dev` thì `WAVES=1` (`--trace-fst`) mới biên dịch được (`zlib.h`).
Verilator 5.020 đôi khi báo `Internal Error: attempted to destroy locked Thread Pool` lúc biên dịch (`-j 0`); chạy
lại hoặc giới hạn số luồng khi biên dịch. Các lượt regression trên máy này dùng cấu hình sau.

```bash
export VL_FLAGS='--binary --timing --assert -j 4 -Wno-fatal -Wno-TIMESCALEMOD +define+SIM'
```

Chạy `unset VL_FLAGS` để trở về cấu hình mặc định của Makefile trước khi dùng `DEFINES` tùy chỉnh.
