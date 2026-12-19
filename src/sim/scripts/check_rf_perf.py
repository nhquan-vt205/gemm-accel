"""Run TC_RF_010 on the original RTL and four isolated BUSY read mutations."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
TC = ROOT / 'src/tc/unit/register_file/TC_RF_010'
TB = ROOT / 'src/tb/unit/register_file'
REGS = Path('src/rtl/register_file/gemm_rf_regs.sv')


def simulate(work):
    subprocess.run([
        'verilator', '--binary', '--timing', '--assert', '-j', '4',
        '-Wno-fatal', '-Wno-TIMESCALEMOD', '+define+SIM',
        '--top-module', 'tb_gemm_register_file', f'+incdir+{TC}',
        '-F', 'src/tb/unit/register_file/tb_gemm_register_file.f', '-o', 'Vtb',
    ], cwd=work, check=True, stdout=subprocess.DEVNULL, timeout=300)
    return subprocess.run(
        ['./obj_dir/Vtb', f'+TC_DIR={TC}', '+SEED=1'], cwd=work,
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=30,
    )


def main():
    source = (ROOT / REGS).read_text()
    with tempfile.TemporaryDirectory() as tmp:
        # Expected snapshots for the four stalled reads in TC_RF_010.
        for signal, offset, expected in [
            (None, None, None),
            ('total', '2c', 6),
            ('load', '30', 14),
            ('comp', '34', 22),
            ('store', '38', 29),
        ]:
            work = Path(tmp) / (signal or 'baseline')
            for name in ('pkg', 'register_file'):
                shutil.copytree(ROOT / 'src/rtl' / name, work / 'src/rtl' / name)
            shutil.copytree(TB, work / 'src/tb/unit/register_file')
            if signal:
                target = f'rd_data = i_perf_{signal};'
                if source.count(target) != 1:
                    raise SystemExit(f'Expected one mutation site for {target}')
                mutant = f"rd_data = busy_flag ? 32'hDEAD_BEEF : i_perf_{signal};"
                (work / REGS).write_text(source.replace(target, mutant))

            run = simulate(work)
            if not signal:
                if run.returncode or 'TEST PASSED (TC_RF_010)' not in run.stdout:
                    raise SystemExit(f'Baseline failed\n{run.stdout}')
                print('Baseline PASS')
                continue

            # A crash, compile error or unrelated assertion is not a detection.
            mismatch = re.search(
                rf'\[PERF@AR .*araddr=0x600000{offset} .*exp=0x{expected:08x} act=0xdeadbeef .*FAIL',
                run.stdout,
            )
            if not run.returncode or not mismatch or 'TEST FAILED: checks=' not in run.stdout:
                raise SystemExit(f'Missing expected {signal} failure\n{run.stdout}')
            print(f'PASS {signal} mutation detected at 0x{offset} (expected {expected}, got 0xDEADBEEF)')


if __name__ == '__main__':
    main()
