# Báo cáo khối Local SRAM (`gemm-accel`)

Thư mục này chứa mã nguồn LaTeX và bản PDF đã biên dịch sẵn của báo cáo kỹ thuật khối `gemm_local_sram` (Scratchpad Memory). Bản PDF (`report.pdf`) có 18 trang:

- 1 trang bìa;
- 2 trang mục lục và danh mục (`i`–`ii`);
- 15 trang nội dung chính (`1`–`15`), trong đó có mục tài liệu tham khảo.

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

Có 1 ảnh trong `graphics/waves/`: `spm_pingpong.png`, ảnh chụp thật cửa sổ Wave của QuestaSim 2021.2 khi chạy kịch bản ping-pong hai bank (`TC_SPM_005`) với testbench `tb_gemm_local_sram`. Trong báo cáo, kịch bản chỉ được gọi theo tên mô tả, không ghi mã TC.

## Nguồn số liệu

Mọi số liệu trong báo cáo lấy từ RTL trong `src/rtl/local_sram/` và từ log mô phỏng thật trên QuestaSim 2021.2 và Verilator 5.020. Các số liệu đó gồm:

- độ trễ đọc, số truy cập đồng thời và băng thông đo trên kịch bản ping-pong (`TC_SPM_005`, lượng dữ liệu của lát 32×32×32), đem so với lý thuyết;
- số lượt kiểm tra và kết quả cài lỗi;
- xung nhịp tối đa từ tổng hợp Vivado 2025.2 (Artix-7 `xc7a100tcsg324-1`, ràng buộc 10 ns), riêng SPM và SPM nối với Systolic Array.
