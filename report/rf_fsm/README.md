# Báo cáo khối Register File (`gemm-accel`)

Báo cáo sử dụng mẫu `report/template/`. Chương hiện có trình bày khối `gemm_register_file`. Testbench
mô phỏng các tín hiệu từ Main FSM. Chương Main FSM sẽ được bổ sung sau khi có RTL và kết quả kiểm chứng.

## Biên dịch

Chọn **pdfLaTeX** trên Overleaf hoặc chạy từ thư mục gốc của dự án.

```bash
cd report/rf_fsm
latexmk -pdf report.tex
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
\endgroup
```

Chương dùng nhãn có tiền tố `rf` sau loại nhãn, ví dụ `tab:rf_ports` và `fig:rf_wave_start`.
Chỉ dùng một lời mở đầu và một trang bìa cho báo cáo chung. Số liệu kiểm thử riêng của khối
lấy từ `register_file/pat` và `register_file/random`. Hai danh sách `unit` và `smoke` thay đổi khi thêm khối.

## Các thông tin cần điền ở trang bìa (`report.tex`)

- `\coursename{...}`: tên môn học / đồ án
- `\advisor{...}`: họ tên giảng viên hướng dẫn
- `\stuname{...}`: MSSV của sinh viên thực hiện

## Ảnh waveform

Toàn bộ 6 ảnh trong `graphics/waves/*.png` là ảnh chụp màn hình thật từ GTKWave 3.3.116 mở file VCD do Verilator 5.020
sinh khi chạy `TC_RF_004`, `TC_RF_009`, `TC_RF_011`, `TC_RF_013`, `TC_RF_014`, `TC_RF_016` (SEED 1). Tạo lại bằng:

```bash
report/rf_fsm/scripts/make_waves.sh          # cả 6 ảnh
ONLY="rf_tc004_start" report/rf_fsm/scripts/make_waves.sh   # một ảnh
```

Script build TC với `--trace` (VCD), mở GTKWave với preset tín hiệu, đặt vùng zoom và marker có tên bằng Tcl, rồi trên
WSL gọi `scripts/capture_window.ps1` (PowerShell phía Windows) để chụp cửa sổ và cắt viền. Ngoài WSL, script mở GTKWave
đúng vùng zoom/marker để tự chụp.
