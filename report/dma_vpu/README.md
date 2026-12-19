# Báo cáo khối DMA Engine và VPU (`gemm-accel`)

Thư mục này chứa mã nguồn LaTeX và bản PDF đã biên dịch sẵn (`report.pdf`, tổng 44 trang gồm 1 trang bìa, 3 trang mục lục/danh mục `i`–`iii` và 40 trang nội dung chính `1`–`40`) của báo cáo kỹ thuật hai khối `gemm_dma_engine` và `gemm_vpu`, được xây dựng theo mẫu `report/template/`.

## Biên dịch

Dự án sử dụng `pdfLaTeX` thuần (không dùng `minted`, không cần `--shell-escape`, không phụ thuộc `bibtex` hay thư mục tài liệu tham khảo). Trên Overleaf chọn Compiler = **pdfLaTeX**, hoặc biên dịch cục bộ bằng:

```bash
pdflatex report.tex
pdflatex report.tex
pdflatex report.tex
```

## Các thông tin cần điền ở trang bìa (`report.tex`)

- `\coursename{...}`: tên môn học / đồ án
- `\advisor{...}`: họ tên giảng viên hướng dẫn
- `\stuname{...}`: MSSV của sinh viên thực hiện

## Ảnh waveform

Toàn bộ 11 ảnh trong `graphics/waves/*.png` là ảnh chụp màn hình thật từ GTKWave 3.3.104 mở các file `waves.fst` sinh ra bởi Verilator 5.020.
