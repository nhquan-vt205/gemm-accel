# Báo cáo khối Systolic Array (`gemm-accel`)

Thư mục này chứa mã nguồn LaTeX và bản PDF đã biên dịch sẵn của báo cáo kỹ thuật khối `gemm_systolic_array`. Bản PDF (`report.pdf`) có 18 trang:

- 1 trang bìa;
- 2 trang mục lục và danh mục (`i`–`ii`);
- 15 trang nội dung chính (`1`–`15`).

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

Có 2 ảnh trong `graphics/waves/`: `sa_32_start.png` và `sa_32_end.png`, ảnh chụp thật cửa sổ Wave của QuestaSim 2021.2 ở đầu và cuối lượt tính lát 32×32×32 (job 0 của `TC_SA_002`) với testbench `tb_gemm_systolic_array`. Trong báo cáo, kịch bản chỉ được gọi theo tên mô tả, không ghi mã TC.

## Nguồn số liệu

Mọi số liệu trong báo cáo lấy từ RTL trong `src/rtl/systolic_array/` và từ log mô phỏng thật trên QuestaSim 2021.2 và Verilator 5.020. Các số liệu đó gồm:

- số chu kỳ tính của lát 32×32×32 (535 chu kỳ) đem so với công thức lý thuyết;
- số lượt kiểm tra;
- xung nhịp tối đa từ tổng hợp Vivado 2025.2 (Artix-7 `xc7a100tcsg324-1`, ràng buộc 10 ns).
