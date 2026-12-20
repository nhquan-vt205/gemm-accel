"""Run targeted Register File mutations on a temporary copy of the RTL.

Directed group (M01-M14): RTL assertions are compiled out so that only the testbench
checker, scoreboard and register reads can detect the fault. Each fault runs its
directed testcase and TC_RF_018 with SEED=1.
Random group (R1-R4): RTL assertions stay enabled; each fault runs the three
generated streams with SEED=1.
A compile error or timeout is never counted as a detection.
"""
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TB = Path('src/tb/unit/register_file')
RTL = Path('src/rtl/register_file')
TC = ROOT / 'src/tc/unit/register_file'
REGS, AXIL, PERF = 'gemm_rf_regs.sv', 'gemm_axil_slave.sv', 'gemm_rf_perf.sv'

ACCEPT_BUSY = (REGS, [('assign idle      = !busy_flag && !i_soft_busy && !o_soft_req;',
                       'assign idle      = !i_soft_busy && !o_soft_req;')])

# Code, description, target testcase, (file, [(before, after), ...]).
DIRECTED = [
    ('M01', 'START accepted while busy', 'TC_RF_005', ACCEPT_BUSY),
    ('M02', 'SOFT_RESET no longer blocks START', 'TC_RF_006',
     (REGS, [('assign start_cmd = ctrl_wr && wr_data[2] && !wr_data[1];',
              'assign start_cmd = ctrl_wr && wr_data[2];')])),
    ('M03', 'DESC_PTR ignores wstrb', 'TC_RF_002',
     (REGS, [('if (wr_strb[b]) desc_ptr', "if (1'b1) desc_ptr")])),
    ('M04', 'START accepted on i_soft_clr', 'TC_RF_009',
     (REGS, [('assign accept    = start_cmd && idle && !i_soft_clr;',
              'assign accept    = start_cmd && idle;')])),
    ('M05', 'BUSY and DONE swapped in STATUS', 'TC_RF_004',
     (REGS, [('err_flag, busy_flag, done_flag}', 'err_flag, done_flag, busy_flag}')])),
    ('M06', 'CTRL ignores wstrb[0]', 'TC_RF_006',
     (REGS, [('(wr_addr == W_CTRL) && wr_strb[0];', '(wr_addr == W_CTRL);')])),
    ('M07', 'CTRL decoded from addr[5:2] only', 'TC_RF_003',
     (REGS, [('(wr_addr == W_CTRL) && wr_strb[0];',
              '(wr_addr[3:0] == W_CTRL[3:0]) && wr_strb[0];')])),
    ('M08', 'Default read returns DESC_PTR', 'TC_RF_003',
     (REGS, [("default:     rd_data = 32'd0;", 'default:     rd_data = desc_ptr;')])),
    ('M09', 'PERF_TOTAL wraps to 0', 'TC_RF_011',
     (PERF, [('if (cnt_total != SAT)', "if (1'b1)")])),
    ('M10', 'START does not clear PERF', 'TC_RF_011',
     (REGS, [('assign o_perf_clr = accept || i_soft_clr;', 'assign o_perf_clr = i_soft_clr;')])),
    ('M11', 'BVALID drops without BREADY', 'TC_RF_014',
     (AXIL, [('if (s_axi_bvalid  && s_axi_bready)  s_axi_bvalid', 'if (s_axi_bvalid)  s_axi_bvalid')])),
    ('M12', 'AR accepted while R is pending', 'TC_RF_015',
     (AXIL, [('assign s_axi_arready = ~s_axi_rvalid;', "assign s_axi_arready = 1'b1;")])),
    ('M13', 'AW accepted while B is pending', 'TC_RF_014',
     (AXIL, [('assign s_axi_awready = ~aw_v & ~s_axi_bvalid;', 'assign s_axi_awready = ~aw_v;')])),
    ('M14', 'DONE keeps BUSY set', 'TC_RF_007',
     (REGS, [("done_flag <= 1'b1;\n          busy_flag <= 1'b0;", "done_flag <= 1'b1;")])),
]

RANDOM = [
    ('R1', 'ERR_CODE loses bit 0',
     (REGS, [('err_code  <= i_err_code;', "err_code  <= {i_err_code[3:1], 1'b0};")])),
    ('R2', 'PERF_LOAD does not saturate',
     (PERF, [('if (i_load  && cnt_load  != SAT)', 'if (i_load)')])),
    ('R3', 'START accepted while busy', ACCEPT_BUSY),
    ('R4', 'i_soft_busy does not mask STATUS',
     (REGS, [("assign status = i_soft_busy ? 32'h0000_0002", "assign status = 1'b0 ? 32'h0000_0002")])),
]
STREAMS = ['random_s101', 'random_s102', 'random_s103']


def prepare(work, mutation, rtl_sva):
    for name in ('pkg', 'register_file'):
        shutil.copytree(ROOT / 'src/rtl' / name, work / 'src/rtl' / name)
    shutil.copytree(ROOT / TB, work / TB)
    if mutation:
        name, edits = mutation
        path = work / RTL / name
        source = path.read_text()
        for before, after in edits:
            if source.count(before) != 1:
                raise SystemExit(f'Expected one mutation site in {name}: {before!r}')
            source = source.replace(before, after)
        path.write_text(source)
    if not rtl_sva:
        for path in (work / RTL).glob('*.sv'):
            path.write_text(path.read_text().replace('`ifdef SIM', '`ifdef RTL_SVA_DISABLED'))


def build(work, incdir):
    subprocess.run(['verilator', '--binary', '--timing', '--assert', '-j', '2',
                    '-Wno-fatal', '-Wno-TIMESCALEMOD', '+define+SIM',
                    '--top-module', 'tb_gemm_register_file', f'+incdir+{incdir}',
                    '-F', f'{TB}/tb_gemm_register_file.f', '-o', 'Vtb'],
                   cwd=work, check=True, timeout=600, stdout=subprocess.DEVNULL)


def failed(work, tc):
    run = subprocess.run(['./obj_dir/Vtb', f'+TC_DIR={TC / tc}', '+SEED=1'], cwd=work,
                         timeout=120, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return run.returncode != 0 and 'TEST FAILED' in run.stdout and 'TEST PASSED' not in run.stdout


def run_one(tmp, tag, mutation, rtl_sva, tc):
    work = Path(tmp) / tag
    prepare(work, mutation, rtl_sva)
    directed = (TC / tc / 'tc.sv').exists()
    build(work, TC / tc if directed else TB / 'default_tc')
    if directed:
        return failed(work, tc)
    return [failed(work, s) for s in STREAMS]


def main():
    jobs = {}
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(max_workers=4) as pool:
        for sva, tc in [(False, 'TC_RF_018'), (True, 'TC_RF_018'), (True, 'random_s101')]:
            jobs['base', sva, tc] = pool.submit(run_one, tmp, f'base_{sva}_{tc}', None, sva, tc)
        for code, _, target, mutation in DIRECTED:
            for tc in (target, 'TC_RF_018'):
                jobs[code, tc] = pool.submit(run_one, tmp, f'{code}_{tc}', mutation, False, tc)
        for code, _, mutation in RANDOM:
            jobs[code] = pool.submit(run_one, tmp, code, mutation, True, 'random_s101')
        results = {key: job.result() for key, job in jobs.items()}

    if any(v is True or (isinstance(v, list) and any(v)) for k, v in results.items() if k[0] == 'base'):
        raise SystemExit('Baseline failed')
    print('Baseline PASS (TC_RF_018 with and without RTL SVA, three random streams)')
    caught = random_caught = 0
    for code, text, target, _ in DIRECTED:
        hit, rnd = results[code, target], results[code, 'TC_RF_018']
        caught += hit
        random_caught += rnd
        print(f'{code} {text:<34} {target}: {"FAIL" if hit else "PASS"}  '
              f'TC_RF_018: {"FAIL" if rnd else "PASS"}')
    print(f'Directed testcases detect {caught}/{len(DIRECTED)}; '
          f'TC_RF_018 alone detects {random_caught}/{len(DIRECTED)}')
    for code, text, _ in RANDOM:
        hits = results[code]
        print(f'{code} {text:<34} {sum(hits)}/3 streams fail '
              f'({", ".join(s for s, h in zip(STREAMS, hits) if h)})')
    return 0 if caught == len(DIRECTED) and all(any(results[c]) for c, _, _ in RANDOM) else 1


if __name__ == '__main__':
    sys.exit(main())
