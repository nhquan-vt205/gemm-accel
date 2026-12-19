# Kiểm chứng gemm_main_fsm

[Đặc tả Main FSM](../modules/main_fsm/gemm_main_fsm_spec.pdf) quy định giao diện,
lịch lệnh, quyền sử dụng bank và 15 nhóm assertion. [Testbench](../../src/tb/unit/main_fsm/)
nối trực tiếp Register File RTL với Main FSM. Mọi lệnh START và SOFT_RESET đều đi qua AXI4-Lite.

## Chạy từ thư mục gốc

```bash
make lint
make regress SIM=verilator LIST=main_fsm/pat SEEDS=1,2,3,4,5
make regress SIM=verilator LIST=main_fsm/random SEEDS=1,2,3
make regress SIM=verilator LIST=main_fsm/dma SEEDS=1,2,3
python3 src/sim/scripts/check_fsm_dram.py
python3 src/sim/scripts/check_fsm_dram.py --dma
python3 src/sim/scripts/check_fsm_mutations.py
yosys -s syn/yosys/main_fsm.ys
```

Mỗi lượt phải có `TEST PASSED`, không có lỗi assertion, quá hạn hay `TEST FAILED`.
Regression lưu báo cáo riêng dưới `src/sim/out/regress/`. Tệp `events.txt` và `waves.fst`
của cùng TC và seed dùng chung thư mục chạy giữa hai cấu hình DMA.
Chạy lại đúng cấu hình khi đối chiếu một hình.

## Bộ kiểm thử

| TC_FSM | Tình huống kiểm thử | Điều kiện đạt |
|---|---|---|
| 001 | Ba tác vụ liên tiếp với M=N=K=8, M=N=K=32 và M=1, N=K=4 | Đúng kích thước lệnh, chu kỳ tính và DONE sau lần ghi cuối |
| 002 | Bốn descriptor, stride khác 0, REUSE_B, POST, RELU và QSHIFT=31 | Không nạp lại B, BIAS đổi bank theo POST, bỏ qua NEXT khi LAST |
| 003 | A của job 1 dùng đầu ra INT8 của job 0 | FETCH job 1 được thực hiện trước, LOAD chờ STORE job 0 hoàn tất |
| 004 | Lần lượt đặt từng bit thấp của DESC_PTR rồi chạy lại con trỏ đúng | Không phát DMA, mã 1 sau đúng hai chu kỳ, địa chỉ lỗi bằng con trỏ |
| 005 | 33 ca sai kích thước, căn địa chỉ, stride, cờ, trường dự trữ và phụ thuộc B | Mã 1, đúng địa chỉ và số job đã ghi, kể cả lỗi ở job thứ hai |
| 006 | Chèn lỗi ở LOAD_A, LOAD_B, LOAD_BIAS và FETCH job 2 | Ba lỗi nạp trả mã 2, lỗi FETCH trả mã 4, hai job trước ghi xong |
| 007 | Lỗi STORE đầu tiên, sau đó chạy chuỗi mới | Mã 3, bỏ job còn ở slot và C_HAND, không ghi nhầm địa chỉ cũ |
| 008 | FETCH job 2 lỗi trước khi STORE job 0 báo lỗi trong mô hình DMA | Mã 3 của job 0 thắng, bộ đếm bằng 0 |
| 009 | Reset khi không có tác vụ, FETCH, LOAD, tính, ghi, trùng wr_done và khi cả hai kênh bận | `soft_req` đến khi pha đích còn chạy, đợi DMA, một xung `soft_clr`, không DONE/ERROR, giữ DESC_PTR, bốn PERF về 0, chạy lại thành công |
| 010 | Bảy job M=N=K=32 dùng lại B, kéo dài ghi | Không ghi đè, hai bank C độc lập, `+REQUIRE_OVERLAP` buộc có chu kỳ cả ba pha cùng hoạt động |
| 011 | Lỗi đọc và ghi đồng thời, lỗi ghi trùng cạnh cấp COMPUTE | Giữ lỗi có chỉ số nhỏ nhất, không cấp COMPUTE cho job bị chặn |
| 012 | Reset trùng ghi cuối thành công, reset khi hai kênh cùng bận và kênh ghi báo lỗi trong lúc dừng | Không báo kết quả cho tác vụ bị hủy |
| 013 | Reset khi không có tác vụ và khi FETCH, LOAD, COMPUTE, STORE trên job M=N=K=32, sau mỗi lần đều chạy lại | `soft_req` đến khi pha đích còn chạy, không xóa khi còn burst hoặc phản hồi B, không chờ PE, mỗi lần phục hồi đều DONE |
| 014 | Hàng đi qua biên 4 KiB với INT32 và INT8, stride mặc định hoặc có khoảng đệm tới stride 65.532 byte | Đúng tham số lệnh và địa chỉ từng word, không burst nào vượt biên 4 KiB |
| 015 | Ba job M=N=K=32, hai job sau dùng lại B; giữ LOAD_A của job dùng lại B tới khi job trước còn hai chu kỳ tính | R_RB trùng `pe_done` trên cùng bank B ở mỗi tác vụ, bộ đếm lượt dùng không đổi, không nạp đè B |
| random_s101, s202, s303 | Mỗi bộ 14 chuỗi dài 1–7 job | Đúng lệnh DMA, cấu hình PE, thứ tự ghi, STATUS và PERF |

### Mô hình và giới hạn

- `responders.svh` trả word 15 cùng xung hoàn tất FETCH. Lệnh đọc và ghi mất số beat
  cộng độ trễ 1–16 chu kỳ từ seed mô phỏng và khoảng giữ ghi nếu có.
  Mô hình PE dùng công thức trong mục Timing của đặc tả, kể cả tile cuối thiếu hàng.
- `dma.list` bật `+define+FSM_DMA` cho 001–008, 010, 013, 014 và ba bộ random.
  Các ca 009, 011, 012 và 015 cần mô hình phản hồi để đặt sự kiện đúng cạnh, nên chỉ chạy với mô hình DMA.
  DMA RTL giao tiếp với slave AXI mô phỏng trong `dma_link.svh`. Slave có thể chặn AR và W,
  trả lỗi qua RRESP hoặc BRESP. Slave giữ các giao dịch đang chờ qua reset mềm.
  Mỗi burst phải là INCR, 1–16 beat, mỗi beat 4 byte và thuộc cùng một trang 4 KiB.
  Địa chỉ từng word được tính lại theo hàng và stride. Khi lệnh thành công và không
  bị hủy, số word phải bằng số hàng nhân số word mỗi hàng.
  DMA quyết định độ trễ thực tế, nên thứ tự hai lỗi
  và thời điểm slot đầy có thể khác cấu hình dùng mô hình DMA.
- `scoreboard.svh` kiểm tra tham số lệnh độc lập từ word descriptor, theo dõi bank
  đến PE done hoặc STORE done, so sánh các bộ đếm với số chu kỳ quan sát được.
  Dòng `[COV]` đếm kết quả tác vụ, số chu kỳ chồng ba pha và số lần R_RB trùng
  PE done cùng bank. Đây là đếm sự kiện, không phải tỷ lệ bao phủ mã.
- `check_fsm_dram.py` sinh lại 1.200 chuỗi hợp lệ từ `gemm_sched_model.make_chain`
  với seed 11. Từ trace lệnh RTL, chương trình lấy dữ liệu ở đầu LOAD, tính trên bank
  đã chọn bằng `gemm_golden` và ghi ở phản hồi STORE. So sánh từng byte DRAM với
  `sequential_ref`. Hai cấu hình dùng cùng dữ liệu. Phép thử không kiểm tra số học
  của array RTL hay nội dung từng beat dữ liệu của DMA RTL.
- `check_fsm_mutations.py` chạy bản gốc và sáu bản sao có lỗi. Chỉ tính phát hiện
  khi tiến trình lỗi và log chứa đúng thông báo dự kiến của checker hoặc assertion.
  Bản thứ sáu bỏ phép triệt tiêu giữa R_RB và `pe_done` trong `gemm_bank_sb`.
  Lỗi này chỉ lộ ra khi hai sự kiện rơi vào cùng chu kỳ. Ngoài TC_FSM_015, trong các lượt
  regression chỉ `random_s303` với seed 2 và 3 tạo được tình huống đó.
- Yosys kiểm tra cấu trúc và ánh xạ riêng Main FSM lên 7-series. Cần đặt và định
  tuyến trên FPGA đích để kết luận timing.

### Assertion

| Nhóm | Nơi kiểm tra | Nội dung |
|---|---|---|
| AS-01, 02, 07, 10–12, 15 | gemm_main_fsm | Kênh DMA rỗi, lệnh PE đang chờ, kết quả duy nhất, reset và xóa trạng thái engine |
| AS-03–05 | gemm_bank_sb và gemm_main_fsm | Không tràn hoặc âm, không xung đột bank với job đang dùng |
| AS-06, 08 | gemm_wr_engine và gemm_cp_engine | Thứ tự STORE, cấu hình tính ổn định |
| AS-09 | Cả bốn máy trạng thái | Đúng một bit trạng thái bật |
| AS-13, 14 | gemm_fsm_ctrl | Chặn ngay khi lỗi đến, DONE sau STORE cuối thành công |

Assertion bật bằng `+define+SIM` và `--assert`. Watchdog của testbench giới hạn
60.000 chu kỳ mỗi tác vụ. Việc kiểm tra tiến triển giả định các bên nhận lệnh
cuối cùng trả phản hồi, trừ PE bị soft clear hủy.

## Sinh dữ liệu và xem trace

```bash
out=$(mktemp -d)
python3 model/gen/gen_main_fsm_tc.py --out "$out"
for seed in 101 202 303; do
  python3 model/gen/gen_main_fsm_tc.py --out "$out" --seed "$seed" --count 14
done
diff -ru src/tc/unit/main_fsm "$out"
make sim SIM=verilator TB=tb_gemm_main_fsm TC=unit/main_fsm/TC_FSM_011 SEED=1 WAVES=1
gtkwave src/sim/out/verilator/tb_gemm_main_fsm/run/unit__main_fsm__TC_FSM_011_s1/waves.fst src/tb/unit/main_fsm/TC_FSM_011.gtkw
```

Ba preset `TC_FSM_010.gtkw`, `TC_FSM_011.gtkw`, `TC_FSM_012.gtkw` lưu các mốc của [ảnh chụp trong báo cáo](../../report/rf_fsm/README.md). Dùng `fsm.gtkw` để xem toàn bộ nhóm tín hiệu cho các ca khác.

Để đối chiếu thời gian reset trong STORE ở mục 2.5, chạy với DMA RTL.

```bash
make sim SIM=verilator TB=tb_gemm_main_fsm TC=unit/main_fsm/TC_FSM_013 SEED=1 WAVES=1 DEFINES=+define+FSM_DMA
gtkwave src/sim/out/verilator/tb_gemm_main_fsm/run/unit__main_fsm__TC_FSM_013_s1/waves.fst
```

Trong `tb_gemm_main_fsm`, lấy mẫu `soft_req` ở chu kỳ 2769, `m_axi_wlast`
cùng `m_axi_wvalid` và `m_axi_wready` ở 2797, `m_axi_bvalid` cùng `m_axi_bready`
ở 2798, sau đó `soft_clr` ở 2802. Khoảng chờ này phụ thuộc vào seed.

Mỗi tác vụ trong `stim.txt` bắt đầu bằng
`n count code fail_read fail_write soft_at hold_write ptr`.
Bảy số đầu là thập phân, con trỏ là hex. Theo sau là n dòng, mỗi dòng gồm địa chỉ
và 16 word hex. `count` và `code` là kết quả mong đợi khi không reset.
`fail_read = 4 * idx + dst`, `fail_write = idx`, giá trị -1 tắt chèn lỗi.
`soft_at` từ 1 đến 7 theo thứ tự các tình huống 009, 0 tắt reset.
`hold_write` thêm chu kỳ chờ, -1 và -2 dùng để đồng bộ hai lỗi và chặn quyền tính
trong 011, -3 giữ LOAD_A của job dùng lại B để R_RB trùng `pe_done` trong 015. Các trường điều khiển cạnh chính xác chỉ áp dụng ở cấu hình mô hình DMA.

Mỗi dòng `events.txt` có loại sự kiện, chu kỳ rồi các tham số.
T là START, R là lệnh đọc, P và C là bắt đầu và kết thúc tính,
W và S là lệnh ghi và phản hồi thành công, E là lỗi DMA, F là kết quả tác vụ, X là clear.

## Quét descriptor và chèn lỗi ngẫu nhiên

Chế độ `--sweep` quét 32 giá trị M, 8 giá trị N và 8 giá trị K với cả hai
định dạng đầu ra, tổng cộng 4.096 tác vụ hợp lệ. Tiếp theo là 720 trường hợp
sai một kích thước và 206 trường hợp đặt một bit dự trữ. Kết quả mong đợi
là `done=4096 cfg=926`. Mỗi tác vụ chỉ có một descriptor.

Tạo 1.200 chuỗi độc lập trong thư mục đầu ra, mỗi chuỗi có đúng một lỗi.
Bốn nhóm lỗi luân phiên theo thứ tự mã lỗi. Seed 55 chọn descriptor bị lỗi,
loại LOAD thực sự có trong job và thời gian chờ ghi. Seed 13 điều khiển trễ DMA.

```bash
out=$(mktemp -d)
python3 model/gen/gen_main_fsm_tc.py --out "$out" --sweep
python3 model/gen/gen_main_fsm_tc.py --out "$out" --seed 55 --count 1200 --faults
bin="$PWD/src/sim/out/verilator/tb_gemm_main_fsm/build_default/obj/Vtb_gemm_main_fsm"
for defs in '' '+define+FSM_DMA'; do
  make comp SIM=verilator TB=tb_gemm_main_fsm DEFINES="$defs" || exit 1
  for tc in sweep fault_s55; do
    (cd "$out/$tc" && "$bin" "+TC_DIR=$out/$tc" +SEED=13) || exit 1
  done
done
```

Với `fault_s55`, dòng `[COV]` phải có 300 lần cho mỗi mã lỗi, không có DONE hay soft clear.
