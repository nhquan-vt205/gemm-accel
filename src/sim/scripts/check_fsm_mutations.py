"""Run targeted Main FSM mutations on a temporary copy of the RTL."""
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TB = Path('src/tb/unit/main_fsm')
RTL = Path('src/rtl/main_fsm')
# Mutation, testcase, expected first failure. A compiler error is never a detection.
CASES = [
    ('gemm_rd_engine.sv', '!job.waitp || o_desc_done_cnt == rd_idx', "1'b1",
     '003', 'WAIT_PREV'),
    ('gemm_job_check.sv', 'flags[2] ? prev_b : nxt_b', 'nxt_b',
     '002', 'compute job=1'),
    ('gemm_fsm_ctrl.sv', '(!blk_v || slot_idx < blk_idx)', '(!err_v || slot_idx < err_idx)',
     '011', 'as13_block'),
    ('gemm_rd_engine.sv', 'cleanup || o_soft_clr || go_c', 'o_soft_clr || go_c',
     '007', 'as15_idle'),
    ('gemm_wr_engine.sv', 'i_wr_done && !o_soft_busy && !i_soft_req',
     'i_wr_done && !o_soft_busy', '012', 'DESC_DONE_CNT expected 0 got 1'),
    ('gemm_bank_sb.sv', 'else if (dec && !inc)', 'else if (dec)',
     '015', 'as03_dec'),
]


def simulate(work, tc):
    subprocess.run(['verilator', '--binary', '--timing', '--assert', '-j', '4',
                    '-Wno-TIMESCALEMOD', '+define+SIM', '--top-module', 'tb_gemm_main_fsm',
                    f'+incdir+{TB}/default_tc', '-F', f'{TB}/tb_gemm_main_fsm.f', '-o', 'Vtb'],
                   cwd=work, check=True, timeout=300, stdout=subprocess.DEVNULL)
    return subprocess.run(['./obj_dir/Vtb', f'+TC_DIR={ROOT}/src/tc/unit/main_fsm/TC_FSM_{tc}',
                           '+SEED=1'], cwd=work, timeout=30, text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)


def main():
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        for name in ('pkg', 'register_file', 'dma_engine', 'main_fsm'):
            src = Path('src/rtl') / name
            shutil.copytree(ROOT / src, work / src)
        shutil.copytree(ROOT / TB, work / TB)
        for _, _, _, tc, _ in CASES:
            result = simulate(work, tc)
            if result.returncode or 'TEST PASSED' not in result.stdout:
                raise SystemExit(f'Baseline {tc} failed\n{result.stdout}')
        for name, before, after, tc, message in CASES:
            path = work / RTL / name
            source = path.read_text()
            if source.count(before) != 1:
                raise SystemExit(f'Expected one mutation site in {name}: {before}')
            path.write_text(source.replace(before, after))
            result = simulate(work, tc)
            path.write_text(source)
            if not result.returncode or message not in result.stdout:
                raise SystemExit(f'Unexpected result on {tc}\n{result.stdout}')
            print(f'TC_FSM_{tc} detected {message}', flush=True)


if __name__ == '__main__':
    main()
