#!/usr/bin/env python3
"""Generate gemm_systolic_array testcases (inputs + expected) from the Python models.

Expected values come from the shared models only:
  * row stream (cycle, i, j0, mask, data) and o_pe_done cycle: gemm_systolic_array_model.run
  * C values: cross-checked against gemm_golden.gemm before anything is written

TC directory format (format_version 1), cycle 0 = cycle with i_pe_start = 1:
  jobs.txt        one job per line: j M N K done_cycle n_rows gap clr_cycle
                  gap: idle cycles between the previous job and this start (default_tc only)
                  clr_cycle: -1 = run to done, else i_soft_clr at that cycle (default_tc only)
  job<j>_a.hex    32 words x 256 bit for $readmemh; word i, byte k = A[i][k]
  job<j>_b.hex    32 words x 256 bit for $readmemh; word k, byte j = B[k][j]
  job<j>_exp.txt  one row segment per line: cycle i j0 mask(hex) data(hex, lane c at [32c +: 32])
  meta.json       seeds, generator, job list
Values outside the M x K / K x N matrix are 0 in the files; the TB drives X there.

Usage:
  --preset TC_SA_001 [...] | --preset all   data for directed TCs (tc.sv is hand-written)
  --seed S [--count C] [--jobs J]           random TCs random_s<S> ... random_s<S+C-1>
"""
import argparse
import json
from pathlib import Path
import random
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'model'))
import gemm_golden                                   # noqa: E402
import gemm_systolic_array_model as sa_model         # noqa: E402

P = 8
L_VPU = 4                    # gemm_pkg::VPU_LATENCY
DIM_MAX = 32
TC_ROOT = ROOT / 'src/tc/unit/systolic_array'
DATA_FILES = ('jobs.txt', 'meta.json')

# Directed TC data: list of (M, N, K, fill). Scenario order lives in each tc.sv.
PRESETS = {
    'TC_SA_001': [(8, 8, 4, 'rand')],
    'TC_SA_002': [(32, 32, 32, 'rand'), (20, 12, 8, 'rand'), (8, 8, 4, 'rand'),
                  (2, 4, 4, 'rand'), (1, 4, 4, 'rand')],
    'TC_SA_003': [(1, 4, 8, 'rand'), (7, 12, 8, 'rand'), (9, 20, 8, 'rand'), (15, 28, 8, 'rand'),
                  (17, 4, 8, 'rand'), (25, 12, 8, 'rand'), (31, 28, 8, 'rand'), (32, 20, 8, 'rand')],
    'TC_SA_004': [(16, 16, 4, 'rand'), (16, 16, 8, 'rand'), (16, 16, 12, 'rand'),
                  (16, 16, 28, 'rand'), (16, 16, 32, 'rand'), (8, 8, 16, 'rand')],
    'TC_SA_005': [(8, 8, 32, 'min'), (8, 8, 32, 'max'), (8, 8, 32, 'minmax'), (16, 16, 32, 'alt')],
    'TC_SA_006': [(8, 8, 4, 'rand'), (32, 32, 4, 'rand'), (1, 4, 4, 'rand'), (20, 12, 8, 'rand')],
    'TC_SA_007': [(16, 16, 8, 'rand'), (8, 8, 4, 'rand')],
    'TC_SA_008': [(16, 16, 8, 'rand')] * 5 + [(20, 12, 8, 'rand')],
    'TC_SA_009': [(16, 16, 8, 'rand'), (16, 16, 8, 'rand'), (8, 8, 4, 'rand')],
    'TC_SA_010': [(8, 8, 4, 'rand'), (8, 8, 4, 'rand')],
    'TC_SA_011': [(8, 8, 4, 'rand')],
}
PRESET_SEED_BASE = 1000      # data seed of preset TC_SA_0nn = base + nn


def fill(M, N, K, mode, rng):
    """INT8 operands A (M x K), B (K x N)."""
    if mode == 'rand':
        val_a = lambda i, k: rng.randint(-128, 127)
        val_b = lambda k, j: rng.randint(-128, 127)
    elif mode == 'min':
        val_a = val_b = lambda x, y: -128
    elif mode == 'max':
        val_a = val_b = lambda x, y: 127
    elif mode == 'minmax':
        val_a, val_b = (lambda i, k: -128), (lambda k, j: 127)
    elif mode == 'alt':
        val_a = lambda i, k: -128 if (i + k) % 2 else 127
        val_b = lambda k, j: 127 if (k + j) % 2 else -128
    else:
        raise ValueError(mode)
    A = [[val_a(i, k) for k in range(K)] for i in range(M)]
    B = [[val_b(k, j) for j in range(N)] for k in range(K)]
    return A, B


def expected(A, B, M, N, K, seed):
    """Run the cycle model; cross-check it against the golden GEMM."""
    trace = []
    C, writes, done, done_cnt = sa_model.run(A, B, M, N, K, P, L_VPU, seed=seed, trace=trace)
    ref = gemm_golden.gemm(A, B)
    assert writes == M * N and done_cnt == 1, (M, N, K, writes, done_cnt)
    assert done == sa_model.predict(M, N, K, P, L_VPU), (M, N, K, done)
    assert all(C[i][j] == ref[i][j] for i in range(M) for j in range(N)), (M, N, K)
    for cyc, i, j0, row, mask, _final in trace:
        assert all(row[c] == ref[i][j0 + c] for c in range(P) if mask[c]), (M, N, K, cyc)
    return trace, done


def hex_words(rows, width):
    """rows[w][b] INT8 -> one 256-bit hex word per line, byte b at [8b +: 8]."""
    lines = []
    for w in range(DIM_MAX):
        word = 0
        for b in range(DIM_MAX):
            v = rows[w][b] if w < len(rows) and b < width else 0
            word |= (v & 0xFF) << (8 * b)
        lines.append(f'{word:064x}')
    return '\n'.join(lines) + '\n'


def exp_lines(trace):
    out = []
    for cyc, i, j0, row, mask, _final in trace:
        m = sum(bit << c for c, bit in enumerate(mask))
        data = sum((row[c] & 0xFFFFFFFF if mask[c] else 0) << (32 * c) for c in range(P))
        out.append(f'{cyc} {i} {j0} {m:02x} {data:064x}')
    return '\n'.join(out) + '\n'


def write_tc(out, jobs, meta, force):
    """jobs: list of dict(M, N, K, fill, gap, clr, seed)."""
    out.mkdir(parents=True, exist_ok=True)
    old = [p for p in out.iterdir() if p.name != 'tc.sv']
    if old and not force:
        raise SystemExit(f'{out}: data files exist, use --force to overwrite')
    for p in old:
        p.unlink()
    lines = ['# j M N K done_cycle n_rows gap clr_cycle']
    for j, jb in enumerate(jobs):
        rng = random.Random(jb['seed'])
        A, B = fill(jb['M'], jb['N'], jb['K'], jb['fill'], rng)
        trace, done = expected(A, B, jb['M'], jb['N'], jb['K'], jb['seed'])
        if jb['clr'] > done:
            raise ValueError('clr_cycle after done')
        (out / f'job{j}_a.hex').write_text(hex_words(A, jb['K']))
        (out / f'job{j}_b.hex').write_text(hex_words(B, jb['N']))
        (out / f'job{j}_exp.txt').write_text(exp_lines(trace))
        lines.append(f"{j} {jb['M']} {jb['N']} {jb['K']} {done} {len(trace)} {jb['gap']} {jb['clr']}")
        jb['done'] = done
    (out / 'jobs.txt').write_text('\n'.join(lines) + '\n')
    meta = dict(meta, format_version=1, P=P, L_VPU=L_VPU,
                generator='model/gen/gen_systolic_array_tc.py',
                model='model/gemm_systolic_array_model.py', golden='model/gemm_golden.py',
                jobs=[{k: jb[k] for k in ('M', 'N', 'K', 'fill', 'gap', 'clr', 'seed', 'done')} for jb in jobs])
    (out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
    print(out)


def gen_preset(name, force):
    nn = int(name.split('_')[-1])
    seed0 = PRESET_SEED_BASE + nn
    jobs = [dict(M=m, N=n, K=k, fill=f, gap=0, clr=-1, seed=seed0 * 100 + j)
            for j, (m, n, k, f) in enumerate(PRESETS[name])]
    write_tc(TC_ROOT / name, jobs, dict(tc=name, data_seed=seed0, kind='directed'), force)


def gen_random(seed, n_jobs, clr_prob, out_root, force):
    rng = random.Random(seed)
    jobs = []
    for j in range(n_jobs):
        M = rng.randint(1, DIM_MAX)
        N = 4 * rng.randint(1, DIM_MAX // 4)
        K = 4 * rng.randint(1, DIM_MAX // 4)
        jobs.append(dict(M=M, N=N, K=K, fill='rand', gap=rng.choice([0, 0, 1, 2, 3, 7]),
                         clr=-1, seed=seed * 1000 + j))
        if j < n_jobs - 1 and rng.random() < clr_prob:   # last job always completes
            done = sa_model.predict(M, N, K, P, L_VPU)
            jobs[-1]['clr'] = rng.randint(1, done)   # cycle 0 (start + clr) is TC_SA_010
    write_tc(out_root / f'random_s{seed}', jobs,
             dict(tc=f'random_s{seed}', data_seed=seed, kind='random'), force)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--preset', nargs='+', help="directed TC IDs, or 'all'")
    ap.add_argument('--seed', type=int, help='first data seed of random TCs')
    ap.add_argument('--count', type=int, default=1, help='consecutive data seeds')
    ap.add_argument('--jobs', type=int, default=10, help='jobs per random TC')
    ap.add_argument('--clr-prob', type=float, default=0.15, help='soft clear probability per random job')
    ap.add_argument('--out', type=Path, default=TC_ROOT, help='output root for random TCs')
    ap.add_argument('--force', action='store_true', help='overwrite existing data files (keeps tc.sv)')
    args = ap.parse_args()
    if not args.preset and args.seed is None:
        ap.error('give --preset and/or --seed')
    if args.preset:
        names = sorted(PRESETS) if args.preset == ['all'] else args.preset
        for name in names:
            if name not in PRESETS:
                ap.error(f'unknown preset {name}; known: {", ".join(sorted(PRESETS))}')
            gen_preset(name, args.force)
    if args.seed is not None:
        if args.seed < 1 or args.count < 1 or not 1 <= args.jobs <= 100 or not 0 <= args.clr_prob <= 1:
            ap.error('seed/count >= 1; jobs in 1..100; clr-prob in 0..1')
        for s in range(args.seed, args.seed + args.count):
            gen_random(s, args.jobs, args.clr_prob, args.out, args.force)


if __name__ == '__main__':
    main()
