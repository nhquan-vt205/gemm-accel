# Báo cáo khối Systolic Array (`gemm-accel`)

Thư mục này chứa mã nguồn LaTeX và bản PDF đã biên dịch sẵn của báo cáo kỹ thuật khối `gemm_systolic_array`. Bản PDF (`report.pdf`) có 24 trang:

- 1 trang bìa;
- 2 trang mục lục và danh mục (`i`–`ii`);
- 21 trang nội dung chính (`1`–`21`).

Báo cáo dùng cùng mẫu với báo cáo `report/dma_vpu/`.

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

Có 7 ảnh trong `graphics/waves/*.png`. Cả 7 ảnh đều là ảnh chụp thật cửa sổ Wave của QuestaSim 2021.2, khi chạy các kịch bản `TC_SA_001`, `TC_SA_002`, `TC_SA_004`, `TC_SA_007` và `TC_SA_008` với testbench `tb_gemm_systolic_array`.

## Nguồn số liệu

Mọi số liệu trong báo cáo lấy từ RTL trong `src/rtl/systolic_array/` và từ log mô phỏng thật trên QuestaSim 2021.2 và Verilator 5.020. Các số liệu đó gồm:

- số chu kỳ COMPUTE;
- số lượt kiểm tra;
- coverage;
- kết quả cài lỗi.
