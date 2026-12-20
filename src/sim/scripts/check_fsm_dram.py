"""Replay RTL commands in a banked memory model and compare DRAM with sequential GEMM."""
import argparse
import copy
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'model'))
from gen.gen_main_fsm_tc import random_cases
from gemm_sched_model import sequential_ref
import gemm_golden as golden


def replay(events, jobs, dram):
    # Sample operands on LOAD. Commit the output only at the STORE response.
    banks = {}
    pending = None
    finished = 0
    for event in events:
        op, cycle, *fields = event.split()
        if op == 'R':
            _, dst, base, rows, words, step, bank = fields
            if dst == '3':
                continue
            base = int(base, 16)
            if dst == '2':
                data = [dram.rd32(base + 4*i) for i in range(int(words))]
            else:
                data = [[dram.rd8(base + i*int(step) + k) for k in range(4*int(words))]
                        for i in range(int(rows))]
            banks[dst, bank] = data
        elif op == 'P':
            index, ba, bb, bbias, bc = fields
            job = jobs[int(index)]
            # The SV checker already checked DIM, POST, RELU, QM0 and QSHIFT at pe_start.
            result = golden.gemm(banks['0', ba], banks['1', bb])
            if job['POST']:
                result = golden.post(result, banks['2', bbias], job['QM0'], job['QSH'], job['RELU'])
            banks['C', bc] = result
        elif op == 'W':
            index, base, _, _, step, bank, fmt = fields
            if int(index) != finished or pending is not None:
                raise ValueError(f'out-of-order store at cycle {cycle}')
            pending = int(base, 16), int(step), int(fmt), banks['C', bank]
        elif op == 'S':
            base, step, fmt, matrix = pending
            write = dram.wr8 if fmt else dram.wr32
            for i, row in enumerate(matrix):
                for j, value in enumerate(row):
                    write(base + i*step + j*(1 if fmt else 4), value)
            pending = None
            finished += 1
        elif op == 'F':
            if fields[0] != '0' or finished != len(jobs):
                raise ValueError(f'incomplete task at cycle {cycle}')
            return
        elif op != 'C':
            raise ValueError(event)
    raise ValueError('missing DONE')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--count', type=int, default=1200)
    parser.add_argument('--seed', type=int, default=11)
    parser.add_argument('--sim-seed', type=int, default=7)
    parser.add_argument('--dma', action='store_true', help='instantiate DMA RTL for command timing')
    args = parser.parse_args()
    if args.count < 1:
        parser.error('count must be positive')
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        with (work / 'stim.txt').open('w') as f:
            for stim, _, _ in random_cases(args.seed, args.count):
                f.write(stim)
        subprocess.run(['verilator', '--binary', '--timing', '--assert', '-j', '4',
                        '-Wno-TIMESCALEMOD', '+define+SIM', *(['+define+FSM_DMA'] if args.dma else []),
                        '--top-module', 'tb_gemm_main_fsm',
                        '+incdir+src/tb/unit/main_fsm/default_tc',
                        '-F', 'src/tb/unit/main_fsm/tb_gemm_main_fsm.f',
                        '--Mdir', str(work / 'obj'), '-o', 'Vtb'],
                       cwd=ROOT, stdout=subprocess.DEVNULL, check=True, timeout=300)
        subprocess.run([work / 'obj/Vtb', f'+TC_DIR={work}', f'+SEED={args.sim_seed}'],
                       cwd=work, check=True, timeout=300)
        total = post = reuse = wait = dependencies = 0
        with (work / 'events.txt').open() as events:
            for index, (_, jobs, dram) in enumerate(random_cases(args.seed, args.count), 1):
                header = next(events).split()
                if header[0] != 'T' or int(header[2]) != index:
                    raise ValueError(f'missing start for task {index}')
                expected, done = sequential_ref(jobs, copy.deepcopy(dram), True)
                if done != len(jobs):
                    raise ValueError(f'invalid reference chain {index}')
                replay(events, jobs, dram)
                if expected.b != dram.b:
                    addr = next(a for a in expected.b.keys() | dram.b.keys()
                                if expected.b.get(a) != dram.b.get(a))
                    raise ValueError(f'DRAM mismatch task={index} addr={addr:#x}')
                total += done
                post += sum(j['POST'] for j in jobs)
                reuse += sum(j['REUSE'] for j in jobs)
                wait += sum(j['WAITP'] for j in jobs)
                dependencies += sum(a['C'] == b['A'] for a, b in zip(jobs, jobs[1:]))
            if events.read().strip():
                raise ValueError('extra events after last DONE')
    print(f'DRAM PASS chains={args.count} jobs={total} post={post} reuse={reuse} '
          f'wait={wait} dependencies={dependencies}')


if __name__ == '__main__':
    main()
