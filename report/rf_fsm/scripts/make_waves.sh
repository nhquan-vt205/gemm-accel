#!/usr/bin/env bash
# Chụp ảnh waveform thật cho báo cáo Register File bằng GTKWave:
#   1. Verilator --trace chạy TC, ra VCD (VCD không cần zlib như FST)
#   2. GTKWave mở VCD với preset tín hiệu, Tcl đặt vùng zoom và marker có tên
#   3. Trên WSL: scripts/capture_window.ps1 (PowerShell phía Windows) chụp cửa sổ GTKWave, cắt viền -> PNG
# Cần: verilator, gtkwave, WSL có powershell.exe. Ngoài WSL: script dừng ở bước 2 để tự chụp.
# Chạy: report/rf_fsm/scripts/make_waves.sh [tên ảnh ...]   (mặc định: cả 6 ảnh)
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(git -C "$HERE" rev-parse --show-toplevel)
OUT=$ROOT/report/rf_fsm/graphics/waves
WORK=${WORK:-$(mktemp -d)}
D=TOP.tb_gemm_register_file.dut
PS=/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe
mkdir -p "$OUT"
printf 'hide_sst 1\n' > "$WORK/gtkwaverc"          # ẩn khung SST để dành chỗ cho tín hiệu

if [ -x "$PS" ]; then
  WT=$("$PS" -NoProfile -Command '$env:TEMP' | tr -d '\r')
  cp "$HERE/capture_window.ps1" "$(wslpath "$WT")/rf_capture_window.ps1"
fi

# Build + chạy một TC với VCD (mỗi TC một lần)
run_tc() {
  local tc=$1 dir=$WORK/$1
  [ -f "$dir/waves.vcd" ] && return
  mkdir -p "$dir"
  ( cd "$dir"
    verilator --binary --timing --assert -j 0 -Wno-fatal -Wno-TIMESCALEMOD +define+SIM --trace +define+WAVES \
      --top-module tb_gemm_register_file +incdir+"$ROOT/src/tc/unit/register_file/$tc" \
      -F "$ROOT/src/tb/unit/register_file/tb_gemm_register_file.f" --Mdir obj -o Vtb > build.log 2>&1
    ./obj/Vtb +TC_DIR="$ROOT/src/tc/unit/register_file/$tc" +SEED=1 > run.log 2>&1
    grep -q "TEST PASSED" run.log || { echo "$tc không PASS, xem $dir/run.log"; exit 1; }
    mv waves.fst waves.vcd )   # TB đặt tên waves.fst; với --trace nội dung là VCD
}

# fig <tên ảnh> <TC> <t0_ns> <t1_ns> <marker ...> -- <tín hiệu ...>
#   marker "A:85:start" = marker A tại 85 ns, nhãn "start"
#   tín hiệu: tên tương đối với dut; "-Nhãn" là dòng tiêu đề; bus mặc định hex, hậu tố :d = thập phân
fig() {
  local name=$1 tc=$2 t0=$3 t1=$4; shift 4
  local markers=() m
  while [ "$1" != "--" ]; do markers+=("$1"); shift; done; shift
  if [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $name "* ]]; then return; fi
  run_tc "$tc"
  local gtkw=$WORK/$name.gtkw tcl=$WORK/$name.tcl rows=0
  {
    echo "[timestart] $((t0 * 1000))"
    echo "[size] 1400 700"
    for s in "$@"; do
      rows=$((rows + 1))
      case $s in
        -*) echo "@200"; echo "$s" ;;
        *:d) echo "@24"; echo "$D.${s%:d}" ;;
        *\[*) echo "@22"; echo "$D.$s" ;;
        *) echo "@28"; echo "$D.$s" ;;
      esac
    done
  } > "$gtkw"
  echo "gtkwave::setZoomRangeTimes $((t0 * 1000)) $((t1 * 1000))" > "$tcl"
  for m in "${markers[@]}"; do
    IFS=: read -r k t l <<< "$m"
    echo "gtkwave::setNamedMarker $k $((t * 1000)) \"$l\"" >> "$tcl"
  done
  ( cd "$WORK" && gtkwave -r gtkwaverc -S "$tcl" "$tc/waves.vcd" "$gtkw" > "$name.log" 2>&1 & )
  if [ ! -x "$PS" ]; then
    echo "$name: đã mở GTKWave ($tc, $t0..$t1 ns); tự chụp rồi lưu $OUT/$name.png, đóng cửa sổ để tiếp tục"
    while pgrep -x gtkwave > /dev/null; do sleep 1; done
    return
  fi
  sleep 6
  # Cửa sổ 1452x799 px (gồm bóng đổ): bỏ viền 28 px hai bên, thanh tiêu đề 66 px, phần đen dưới dòng cuối
  local bottom=$((158 + 21 * (rows + 1) + 6))
  "$PS" -NoProfile -ExecutionPolicy Bypass -File "$WT\\rf_capture_window.ps1" -Title "GTKWave - $tc/waves.vcd" \
    -Out "$WT\\$name.png" -CL 28 -CT 66 -CR 28 -CB $((799 - bottom)) | tr -d '\r'
  cp "$(wslpath "$WT")/$name.png" "$OUT/$name.png"
  pkill -x gtkwave || true
  sleep 1
  echo "$OUT/$name.png"
}

fig rf_tc004_start TC_RF_004 25 265 "A:75:CTRL hs" "B:85:start+B" "C:105:STATUS=2" "D:155:PTR busy" "E:235:START 2" -- \
  clk -AW/W s_axi_awvalid s_axi_awready s_axi_wvalid s_axi_wready \
  -Commit wr_fire 'wr_addr[9:0]' s_axi_bvalid s_axi_bready \
  -FSM 'u_regs.desc_ptr[31:0]' o_start_pulse 'o_cfg_desc_ptr[31:0]' busy_flag i_done_pulse \
  -Read s_axi_arvalid s_axi_arready s_axi_rvalid 's_axi_rdata[31:0]'

fig rf_tc013_awskew TC_RF_013 25 335 "A:45:AW=W" "B:105:AW+1" "C:175:AW+2" "D:255:AW+3" "E:315:W+1" -- \
  clk s_axi_awvalid s_axi_awready s_axi_wvalid s_axi_wready 's_axi_wdata[31:0]' \
  wr_fire 'wr_data[31:0]' s_axi_bvalid

fig rf_tc014_bstall TC_RF_014 25 175 "A:55:B wait" "B:115:B hs" "C:125:AW2/W2 hs" "D:155:rdata" -- \
  clk s_axi_awvalid s_axi_awready s_axi_wvalid s_axi_wready wr_fire 'wr_data[31:0]' \
  s_axi_bvalid s_axi_bready s_axi_arvalid s_axi_rvalid 's_axi_rdata[31:0]'

fig rf_tc016_throughput TC_RF_016 25 335 "A:45:W0" "B:75:W1" "C:105:W2" "D:285:R0" "E:305:R1" -- \
  clk s_axi_awvalid s_axi_awready wr_fire s_axi_bvalid 'wr_data[31:0]' \
  s_axi_arvalid s_axi_arready s_axi_rvalid 's_axi_rdata[31:0]'

fig rf_tc009_softreset TC_RF_009 75 345 "A:85:start" "B:105:done" "C:125:soft_busy" "D:175:soft_clr" \
    "E:265:start" "F:325:soft_clr" -- \
  clk wr_fire o_start_pulse 'o_cfg_desc_ptr[31:0]' busy_flag i_done_pulse u_regs.done_flag \
  i_soft_busy i_soft_clr 'u_regs.status[31:0]' s_axi_arvalid s_axi_rvalid 's_axi_rdata[31:0]' \
  i_perf_load 'perf_total[31:0]:d' 'perf_load[31:0]:d'

fig rf_tc011_perfsat TC_RF_011 75 445 "A:95:preload" "B:125:TOTAL sat" "C:165:done" "D:355:START" -- \
  clk o_start_pulse busy_flag i_perf_load i_perf_comp i_perf_store \
  'perf_total[31:0]' 'perf_load[31:0]' 'perf_comp[31:0]' 'perf_store[31:0]:d' \
  i_done_pulse s_axi_rvalid 's_axi_rdata[31:0]'
