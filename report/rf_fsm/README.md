# Báo cáo Register File và Main FSM

[Bản PDF](report.pdf) dùng mẫu `report/template/`. Chương 1 kiểm thử Register File
với tín hiệu Main FSM mô phỏng. Chương 2 nối hai khối RTL và kiểm tra thêm với DMA RTL.

## Biên dịch

Chọn **pdfLaTeX** trên Overleaf hoặc chạy từ thư mục gốc của dự án.

```bash
cd report/rf_fsm
latexmk -pdf report.tex
```

## Tái hiện số liệu Register File từ thư mục gốc

```bash
make lint
make regress SIM=verilator LIST=register_file/pat SEEDS=1,2,3,4,5
make regress SIM=verilator LIST=register_file/random SEEDS=1,2,3
python3 src/sim/scripts/check_rf_perf.py
python3 src/sim/scripts/check_rf_mutations.py
yosys -s syn/yosys/register_file.ys
```

Bảng functional coverage chỉ cộng các dòng `[COV]` của 21 ca với `SEED=1`.
Hai script kiểm thử đột biến chạy trên bản sao tạm. `check_rf_perf.py` đòi hỏi lỗi `PERF@AR` ở đúng địa chỉ,
`check_rf_mutations.py` tái hiện 14 biến thể cho kịch bản có chủ đích và 4 biến thể cho bộ dữ liệu ngẫu nhiên.
Xem [kế hoạch kiểm chứng](../../docs/verification/register_file_vplan.md) để tái hiện các lượt stress.

Số liệu ánh xạ dùng Yosys 0.33 kèm ABC cho Xilinx 7-series, không chèn bộ đệm I/O hay clock.
Để lấy báo cáo tổng hợp riêng bằng Vivado khi đã cài công cụ, chạy
`make synth TOP=gemm_register_file CLK_NS=10 PART=xc7a100tcsg324-1` với mã FPGA phù hợp.
Cần kiểm tra timing sau đặt và định tuyến để kết luận về tần số hoạt động.

## Tái hiện số liệu Main FSM

Chạy các lệnh trong [kế hoạch kiểm chứng Main FSM](../../docs/verification/main_fsm_vplan.md).
Xem [hướng dẫn đọc RTL](../../docs/modules/main_fsm/gemm_main_fsm_guide.pdf) để đối chiếu các trạng thái và bộ đếm.

Ba ảnh trong chương 2 được chụp từ GTKWave 3.3.116 khi mở FST của Verilator
với mô hình DMA, seed 1. Mỗi preset lưu nhóm tín hiệu, mức zoom và các mốc
lấy mẫu. Cạnh lên thứ n ở thời điểm `10*n - 5` ns.

| Ca | Khoảng thời gian (ns) | Mốc lấy mẫu (ns) |
|---|---|---|
| [TC_FSM_010](graphics/waves/fsm_tc010_overlap.png) | 11080–11165 | 11115 nhận lệnh đọc và ghi, 11125 bắt đầu tính |
| [TC_FSM_011](graphics/waves/fsm_tc011_errors.png) | 2230–2330 | 2255 hai lỗi DMA, 2275 PE xong, 2295 báo ERROR |
| [TC_FSM_012](graphics/waves/fsm_tc012_reset.png) | 5790–5930 | 5835 yêu cầu reset, 5845 abort, 5875 DMA kết thúc, 5895 xóa |

Từ thư mục gốc, thay tên ca theo bảng để mở đúng nhóm tín hiệu.
Dùng giá trị ngay trước cạnh lên khi đối chiếu. Nếu chạy lại cùng ca với DMA RTL,
tệp FST của lần chạy đó có thể có các mốc khác.

```bash
tc=TC_FSM_010
make sim SIM=verilator TB=tb_gemm_main_fsm TC=unit/main_fsm/$tc SEED=1 WAVES=1
gtkwave "src/sim/out/verilator/tb_gemm_main_fsm/run/unit__main_fsm__${tc}_s1/waves.fst" "src/tb/unit/main_fsm/$tc.gtkw"
```

## Ghép chương vào báo cáo chung

Dùng phần khai báo của `report.tex` một lần. Nếu biên dịch từ `report/`, chèn đoạn sau trong phần nội dung.
Đặt đường dẫn hình trong nhóm cục bộ để giữ nguyên đường dẫn của các chương khác.

```tex
\clearpage
\begingroup
\graphicspath{{rf_fsm/}}
\input{rf_fsm/chapters/01_register_file.tex}
\clearpage
\input{rf_fsm/chapters/02_main_fsm.tex}
\clearpage
\endgroup
```

Hai chương dùng tiền tố `rf` và `fsm` sau loại nhãn, ví dụ `tab:rf_ports` và `fig:rf_wave_start`.
Chỉ dùng một lời mở đầu và một trang bìa cho báo cáo chung. Số liệu kiểm thử riêng của khối
lấy từ `register_file/pat` và `register_file/random`. Hai danh sách `unit` và `smoke` thay đổi khi thêm khối.

## Các thông tin cần điền ở trang bìa (`report.tex`)

- `\coursename{...}`: tên môn học / đồ án
- `\advisor{...}`: họ tên giảng viên hướng dẫn
- `\stuname{...}`: MSSV của sinh viên thực hiện

## Đối chiếu dạng sóng Register File

Sáu hình trong `graphics/waves/` dùng dữ liệu VCD do Verilator 5.020 tạo với
`SEED=1`, hiển thị trên GTKWave 3.3.116. Để kiểm tra lại tín hiệu, chạy từ thư mục
gốc của dự án. Lệnh dưới đây tạo tệp FST và mở nhóm tín hiệu của testbench.

```bash
tc=TC_RF_004
make sim SIM=verilator TB=tb_gemm_register_file TC=unit/register_file/$tc SEED=1 WAVES=1
gtkwave "src/sim/out/verilator/tb_gemm_register_file/run/unit__register_file__${tc}_s1/waves.fst" src/tb/unit/register_file/rf.gtkw
```

Thay `tc` theo bảng và chọn khoảng thời gian tương ứng trong GTKWave.
Các mốc chú thích trên hình không nằm trong tệp FST.

| Ca kiểm thử | Nội dung | Khoảng thời gian (ns) |
|---|---|---|
| `TC_RF_004` | Nhận lệnh START | 25–265 |
| `TC_RF_013` | AW và W đến lệch nhau | 25–335 |
| `TC_RF_014` | Giữ phản hồi khi BREADY thấp | 25–175 |
| `TC_RF_016` | Thông lượng ghi và đọc | 25–335 |
| `TC_RF_009` | Reset mềm | 75–345 |
| `TC_RF_011` | Bộ đếm hiệu năng bão hòa | 75–445 |
