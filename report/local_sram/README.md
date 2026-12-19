# Báo cáo khối Local SRAM (`gemm-accel`)

Thư mục này chứa mã nguồn LaTeX và bản PDF đã biên dịch sẵn của báo cáo kỹ thuật khối `gemm_local_sram` (Scratchpad Memory). Bản PDF (`report.pdf`) có 27 trang:

- 1 trang bìa;
- 3 trang mục lục và danh mục (`i`–`iii`);
- 23 trang nội dung chính (`1`–`23`).

Báo cáo dùng cùng mẫu với báo cáo `report/systolic_array/`.

## Biên dịch

Dự án dùng `pdfLaTeX` thuần: không dùng `minted`, không cần `--shell-escape`, không cần `bibtex`. Trên Overleaf, chọn Compiler = **pdfLaTeX**. Để biên dịch cục bộ:

```bash
pdflatex report.tex
pdflatex report.tex
pdflatex report.tex
```

Có thể dùng `latexmk` thay cho ba lệnh trên, vì `latexmkrc` đã cấu hình sẵn.

## Các thông tin cần điền ở trang bìa (`report.tex`)

- `\coursename{...}`: tên môn học hoặc đồ án.
- `\advisor{...}`: học hàm, học vị và họ tên giảng viên hướng dẫn.
- `\stuname{...}`: họ tên và MSSV của sinh viên thực hiện.

## Ảnh waveform

Có 7 ảnh trong `graphics/waves/*.png`. Cả 7 ảnh đều là ảnh chụp thật cửa sổ Wave của QuestaSim 2021.2, khi chạy các kịch bản `TC_SPM_001` (2 ảnh), `TC_SPM_004`, `TC_SPM_005`, `TC_SPM_006`, `TC_SPM_008` và `TC_SPM_009` với testbench `tb_gemm_local_sram`.

## Nguồn số liệu

Mọi số liệu trong báo cáo lấy từ RTL trong `src/rtl/local_sram/` và từ log mô phỏng thật trên QuestaSim 2021.2 và Verilator 5.020. Các số liệu đó gồm:

- số chu kỳ và số lượt kiểm tra của từng kịch bản;
- coverage;
- kết quả cài lỗi.
