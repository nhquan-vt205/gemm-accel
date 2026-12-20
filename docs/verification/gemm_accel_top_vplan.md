# Kiểm chứng gemm_accel_top

[Đặc tả hệ thống](../system/gemm_system_spec_v1.0.pdf) quy định 44 port top, bản đồ thanh ghi MMIO,
chuỗi descriptor và luồng vận hành của firmware. [Testbench](../../src/tb/top/accel/) giữ nguyên
toàn bộ RTL: không khối nào bị thay bằng mô hình. Ngoài DUT chỉ có hai thứ: firmware điều khiển
qua master AXI4-Lite và DRAM mô phỏng sau cổng AXI4 master. Descriptor nằm trong chính ảnh DRAM đó,
nên DUT tự nạp chuỗi bằng DMA của nó, đúng như trên hệ thống thật.

Phép kiểm cuối mỗi bài là so từng byte ảnh DRAM của DUT với ảnh tham chiếu do mô hình Python sinh
(`gemm_sched_model` + `gemm_golden`). Mọi sai số học, sai chọn bank, sai địa chỉ hàng, sai định dạng
C hay ghi lạc vùng đều rơi vào phép so này.

## Chạy từ thư mục gốc

```bash
make lint
python3 model/gen/gen_accel_top_tc.py --directed
python3 model/gen/gen_accel_top_tc.py --seed 101 --count 7     # và 202, 303
python3 model/gen/gen_accel_top_tc.py --seed 404 --count 7 --faults   # và 505
make regress SIM=verilator LIST=top/pat SEEDS=1,2,3
make regress SIM=verilator LIST=top/random SEEDS=1,2,3
make regress SIM=verilator LIST=top/burst SEEDS=1
python3 src/sim/scripts/collect_top_perf.py src/sim/out/regress/<run_id>
```

`make regress LIST=top` chạy cả ba list trong một đợt. Mỗi lượt phải có `TEST PASSED`,
không có lỗi assertion, quá hạn hay `TEST FAILED`. Generator không ghi đè thư mục đã có:
xóa `src/tc/top/<tên>` trước khi sinh lại.

## Bộ kiểm thử

| TC_TOP | Tình huống kiểm thử | Điều kiện đạt |
|---|---|---|
| 001 | Một job M=N=K=8, không hậu xử lý, C ra INT32 | Ảnh DRAM khớp golden, STATUS=DONE, DESC_DONE_CNT=1, PERF_TOTAL bằng số chu kỳ BUSY đo được |
| 002 | Một job M=N=K=32 đủ đường hậu xử lý: BIAS, nhân M0, dịch 5, ReLU, C ra INT8 | Đúng 1.024 byte C, không byte nào ngoài vùng C bị ghi |
| 003 | Chuỗi bốn job đổi hình dạng (1×4×4, 32×32×32, 7×12×20, 31×8×4) và đổi định dạng C xen kẽ | Bốn job đúng thứ tự ghi, ping-pong không làm lẫn dữ liệu giữa job |
| 004 | Bốn job dùng lại cùng tile B (REUSE_B), chỉ đổi M | B chỉ được nạp một lần (đếm beat đọc), kết quả bốn job vẫn khớp golden |
| 005 | Job 1 và 2 đọc chính C (INT8) của job trước làm A, có WAIT_PREV | LOAD chờ STORE job trước xong; dữ liệu lan truyền đúng qua DRAM |
| 006 | Stride LDA/LDB/LDC khác 0 và hàng cắt ngang biên 4 KiB cho cả INT32 lẫn INT8 | Không burst nào vượt trang 4 KiB; byte đệm giữa hàng không bị ghi |
| 007 | Descriptor giữa chuỗi có LDA nhỏ hơn độ dài hàng; sau đó chạy chuỗi hợp lệ; cuối cùng DESC_PTR lệch 4 byte | Mã 1 với đúng ERR_DESC_ADDR và DESC_DONE_CNT, không phát lệnh DMA khi con trỏ lệch, chuỗi hợp lệ sau đó vẫn DONE |
| 008 | SLVERR khi đọc A của job 1; SLVERR khi nạp descriptor job 2 | Mã 2 và mã 4, DESC_DONE_CNT bằng chỉ số job hỏng, job trước đó đã ghi đủ kết quả |
| 009 | SLVERR trên phản hồi B khi ghi C của job 1 | Mã 3, hai job sau không chạy, vùng C dở dang được loại khỏi phép so |
| 010 | Soft reset giữa chuỗi bốn job 32×32×32 (một lần sâu trong chuỗi, một lần ngay sau START), mỗi lần chạy lại | BUSY về 0, bốn PERF về 0, giữ DESC_PTR, không DONE/ERROR, lần chạy lại cho DRAM đúng |
| 011 | Cùng một chuỗi khởi động ba lần liên tiếp | Ba lần cho cùng DESC_DONE_CNT và cùng ảnh DRAM; bộ đếm PERF xóa ở mỗi tác vụ mới |
| 012 | Biên kích thước: M=1, M=31, M=32, N=4, N=32, K=4, K=32 trong một chuỗi năm job | Tile cuối thiếu hàng vẫn đúng, không ghi quá biên vùng C |
| random_s101, s202, s303 | Mỗi bộ 7 chuỗi dài 1 … 7 job do `make_chain` sinh: stride, REUSE_B, WAIT_PREV, phụ thuộc A ← C, POST và ReLU ngẫu nhiên | Ảnh DRAM khớp thực thi tuần tự của mô hình, STATUS và DESC_DONE_CNT đúng |
| fault_s404, s505 | Mỗi bộ 7 chuỗi, mỗi chuỗi một lỗi AXI ngẫu nhiên (đọc A hoặc B, nạp descriptor, ghi C) ở job ngẫu nhiên | Đúng mã lỗi 2/3/4, đúng địa chỉ descriptor lỗi, các job trước vẫn ghi đủ |
| burst.list | TC_TOP_002, 003, random_s202, fault_s505 với MAX_BURST_BEATS = 1, 4, 64, 256 và STALL_LVL = 0, 3 | Kết quả không đổi theo cấu hình burst và mức chờ DRAM; chỉ số chu kỳ thay đổi |

### Mô hình và giới hạn

- DRAM mô phỏng (`dram_slave.svh`) là bộ nhớ thưa theo byte: chỉ byte nào testcase nạp hoặc DUT
  ghi mới tồn tại, nên một lần ghi ra ngoài vùng C lộ ra ngay ở phép so cuối bài. Slave nhận một
  burst mỗi chiều, chèn chờ ở AR, R, AW và W theo simulation seed (`STALL_LVL` 0 … 3 đặt xác suất chờ),
  và kiểm tra mọi burst: INCR, 4 byte một beat, không quá `MAX_BURST_BEATS` beat, nằm gọn trong
  một trang 4 KiB, WLAST đúng beat cuối.
- Lỗi AXI được chèn theo địa chỉ, không theo thứ tự lệnh: burst nào chạm địa chỉ do testcase chỉ
  định thì trả SLVERR. Nhờ vậy testcase chỉ cần biết địa chỉ A, B, BIAS, C hay descriptor của job
  muốn làm hỏng. Với lỗi ghi, phần C đã vào DRAM trước khi slave trả SLVERR là không xác định, nên
  generator đánh dấu vùng C của job hỏng là vùng bỏ qua.
- `collect_top_perf.py` chỉ đọc lại dòng `[PERF]` trong log đã lưu, không mô phỏng lại. Mỗi tác vụ
  in: bốn bộ đếm PERF, số chu kỳ array bận, số chu kỳ có hai hoặc ba pha cùng chạy, số burst và số
  beat AXI mỗi chiều, số chu kỳ DRAM giữ chờ. Đây là số đếm thô, không phải tỷ lệ bao phủ mã.
- Testbench kiểm `PERF_TOTAL` bằng đúng số chu kỳ từ cạnh START tới cạnh DONE/ERROR quan sát trực
  tiếp trong DUT. Ba bộ đếm pha chỉ được kiểm là không vượt `PERF_TOTAL`; việc đối chiếu từng bộ đếm
  pha với lịch lệnh đã làm ở [vplan Main FSM](main_fsm_vplan.md).
- Phân chia công việc giữa các cấp: số học của array và VPU, bố trí bank của scratchpad, cắt burst
  của DMA và từng quy tắc của Register File đã kiểm ở cấp unit. Cấp top kiểm phần không cấp nào
  kiểm được: nối dây 44 port, dữ liệu đi trọn vòng DRAM → scratchpad → array → VPU → scratchpad →
  DRAM, quyền dùng bank giữa ba pha, và giao diện firmware.
- Mô hình DRAM không mô phỏng độ trễ thật của DDR hay AXI interconnect, cũng không có nhiều giao
  dịch chồng nhau. Số chu kỳ đo được là cận dưới của hệ thống thật; kết luận về thông lượng cần
  đo lại trên FPGA.

### Kết quả đo lần chạy 2026-12-20

Verilator 5.020, 28 bài × seed 1 và 2 (`LIST=top`) cộng `top/pat` và `top/random` với seed 3, 4, 5:
107 lượt, tất cả `TEST PASSED`, không lỗi assertion. Số liệu dưới lấy từ dòng `[PERF]` của seed 1,
baseline nghĩa là `MAX_BURST_BEATS=16`, `STALL_LVL=2`. Đỉnh lý thuyết là P² = 64 MAC mỗi chu kỳ.

| Bài | Cấu hình | MAC | PERF_TOTAL | LOAD | COMPUTE | STORE | MAC/chu kỳ | Tỉ lệ sử dụng PE (%) |
|---|---|---|---|---|---|---|---|---|
| TC_TOP_002 (1 job 32³) | baseline | 32.768 | 2.328 | 1.165 | 536 | 583 | 14,1 | 22,0 |
| TC_TOP_002 (1 job 32³) | 256 beat, DRAM không chờ | 32.768 | 1.383 | 553 | 536 | 263 | 23,7 | 37,0 |
| TC_TOP_010 (4 job 32³) | baseline | 131.072 | 5.820 | 4.511 | 2.144 | 2.279 | 22,5 | 35,2 |
| TC_TOP_003 (4 job hỗn hợp) | 1 beat | 35.456 | 6.167 | 2.709 | 671 | 3.392 | 5,7 | 9,0 |
| TC_TOP_003 | 4 beat | 35.456 | 3.636 | 1.733 | 671 | 1.638 | 9,8 | 15,2 |
| TC_TOP_003 | baseline (16 beat) | 35.456 | 2.970 | 1.506 | 671 | 1.176 | 11,9 | 18,6 |
| TC_TOP_003 | 64 beat | 35.456 | 2.841 | 1.430 | 671 | 1.083 | 12,5 | 19,5 |
| TC_TOP_003 | 256 beat | 35.456 | 2.809 | 1.419 | 671 | 1.073 | 12,6 | 19,7 |
| TC_TOP_003 | DRAM không chờ | 35.456 | 1.879 | 762 | 671 | 681 | 18,9 | 29,5 |
| TC_TOP_003 | DRAM chờ nhiều | 35.456 | 5.286 | 2.880 | 671 | 2.242 | 6,7 | 10,5 |

Bốn điều rút ra từ bảng:

1. Một descriptor đơn lẻ không chồng pha được: với TC_TOP_002, LOAD + COMPUTE + STORE = 2.284 trên
   PERF_TOTAL = 2.328 và số chu kỳ chồng pha bằng 0. Ping-pong chỉ có việc khi chuỗi có từ hai job.
   Trong chuỗi bốn job cùng hình dạng, 4 × 2.328 = 9.312 chu kỳ nếu chạy rời, so với 5.820 chu kỳ
   khi nối chuỗi: nhanh gấp 1,60 lần.
2. Thiết kế bị DRAM giới hạn, không bị array giới hạn. COMPUTE chiếm trung vị 21 % PERF_TOTAL,
   LOAD chiếm 48 %. Ngay cả khi DRAM không chờ và burst dài 256 beat, tỉ lệ sử dụng PE chỉ đạt 37 % đỉnh.
3. Chốt `MAX_BURST_BEATS = 16` (D-36) nằm đúng chỗ gãy của đường cong: từ 1 lên 4 beat giảm 41 %
   số chu kỳ, 4 lên 16 giảm thêm 18 %, 16 lên 64 chỉ còn 4,3 %, 64 lên 256 là 1,1 %.
4. Mức chờ của DRAM mô phỏng đổi tổng số chu kỳ gần ba lần (1.879 … 5.286 trên cùng một bài), nên
   mọi con số trên chỉ dùng để so sánh tương đối giữa các cấu hình, không phải dự báo thông lượng
   trên FPGA.

### Assertion

Toàn bộ 60 assertion viết trong RTL của Register File, Main FSM, Scratchpad, Systolic Array và VPU
đều được biên dịch và chạy trong mọi bài top (`verilator --assert`). Bảng dưới gom theo khối; nội
dung từng assertion xem vplan của khối đó.

| Khối | Số assertion | Nơi kiểm tra |
|---|---|---|
| gemm_register_file (`gemm_axil_slave`, `gemm_rf_regs`, top) | 11 | [register_file_vplan.md](register_file_vplan.md) |
| gemm_main_fsm (`gemm_fsm_ctrl`, `gemm_bank_sb`, ba engine, top) | 24 | [main_fsm_vplan.md](main_fsm_vplan.md) |
| gemm_local_sram | 8 | [local_sram_vplan.md](local_sram_vplan.md) |
| gemm_systolic_array (gồm `gemm_drain`) | 8 | [systolic_array_vplan.md](systolic_array_vplan.md) |
| gemm_vpu | 6 | [vpu_vplan.md](vpu_vplan.md) |

`gemm_dma_engine` không có assertion trong RTL: bộ quy tắc của nó nằm trong
`src/tb/unit/dma_engine/sva/`, chỉ chạy ở cấp unit. Ở cấp top, ràng buộc giao thức của DMA được
DRAM mô phỏng kiểm trực tiếp trên từng burst.
