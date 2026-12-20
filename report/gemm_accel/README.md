# Báo cáo Đồ án môn học Kỹ thuật Máy tính: gemm_accel

Báo cáo chung của cả project, HK261, đề tài HK261-DAGD1-580.
Quy chuẩn: [TECHNICAL_WRITING_STYLE.md](../../TECHNICAL_WRITING_STYLE.md), [REPORT_STRUCTURE_GUIDE.md](../../REPORT_STRUCTURE_GUIDE.md).

## Biên dịch

```sh
cd report/gemm_accel
latexmk -pdf report.tex      # ra report.pdf
latexmk -c                   # dọn file tạm
```

## Cấu trúc

```text
report.tex                 preamble, bìa, thứ tự input
hcmut-report.cls           class của các report khối, đổi LoadClass sang report để có \chapter
frontmatter/               tóm tắt, từ viết tắt
chapters/01..07_*.tex      bảy chương
chapters/blocks/           phần thiết kế (<khối>_design) và kiểm chứng (<khối>_verify) của sáu khối,
                           chương 5 và chương 6 \input các file này
backmatter/                tài liệu tham khảo, phụ lục (phụ lục đang tắt)
graphics/waves/            waveform, chụp từ Questa Sim bằng waves/capture.py
graphics/diagram/          sơ đồ khối
waves/                     specs.py khai báo từng hình, capture.py chụp lại
```

## Waveform

Mọi waveform đều chụp từ cửa sổ Wave của Questa Sim 2021.2. `waves/specs.py` khai báo mỗi hình:
testbench, testcase, khoảng thời gian, cursor và danh sách tín hiệu. `waves/capture.py` biên dịch
bằng `make comp SIM=questa`, mở `vsim -gui` trên màn hình ảo Xvfb, chụp bằng `xwd` rồi cắt ảnh.

```sh
cd report/gemm_accel/waves
python3 capture.py                     # chụp lại mọi hình
python3 capture.py top_tc002_job       # chụp một hình
python3 capture.py top_tc002_job --crop  # chỉ cắt lại ảnh đã chụp
```

Cần `vsim`, `Xvfb`, `xwd`, ImageMagick `convert` và `python3-PIL`. Thư mục làm việc: `/tmp/gemm_waves/<tên hình>`.

## Ô khung

Báo cáo đã viết đủ; `report.tex` đặt `\khungfalse`. Khi thêm mục mới chưa viết, dùng `\khung{...}`
và đặt lại `\khungtrue` để thấy ô.

```sh
grep -c '\\khung{' chapters/*.tex chapters/blocks/*.tex frontmatter/*.tex
```

## Phạm vi

Dừng ở kiểm chứng mô phỏng. Không có số tài nguyên, tần số, part FPGA hay Vivado; giai đoạn 2 đo lại rồi thêm vào.
Độ dài hiện tại 136 trang, trong khoảng 50-150 trang khoa cho phép.
