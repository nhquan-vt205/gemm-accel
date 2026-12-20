#!/usr/bin/env python3
"""Generate gemm_accel_top end-to-end testcases. See docs/verification/gemm_accel_top_vplan.md.

Every testcase is pure data: the DUT reads descriptors and matrices from the DRAM
image through its own AXI4 master, so the testbench needs no per-TC SystemVerilog.

TC directory format (format_version 1), all fields hex unless stated:
  dram.hex  "<addr> <byte>"  DRAM image before the first START (descriptors included)
  ref.hex   "<addr> <byte>"  DRAM image expected after the last task
  stim.txt  one line per task:
            <ptr> <cnt> <code> <err_addr> <rd_err> <wr_err> <ign_addr> <ign_len> <soft>
              ptr      DESC_PTR written before START
              cnt      expected DESC_DONE_CNT
              code     expected STATUS.ERR_CODE (0 = DONE)
              err_addr expected ERR_DESC_ADDR
              rd_err   DRAM address whose read burst returns SLVERR (ffffffff = none)
              wr_err   DRAM address whose write burst returns SLVERR (ffffffff = none)
              ign_addr/ign_len  bytes excluded from the DRAM compare (partial store)
              soft     0 = run to DONE/ERROR, n > 0 = SOFT_RESET n cycles after START
  meta.json jobs per task, dimensions and MAC counts (report input, not checked)

Expected data comes from the shared model only (gemm_sched_model / gemm_golden).

Usage:
  --directed                  TC_TOP_001 … TC_TOP_012
  --seed S [--count C]        random_s<S>, C random chains in one TC
  --seed S --faults           fault_s<S>, one injected AXI fault per chain
"""
import argparse
import copy
import json
from pathlib import Path
import random
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'model'))
from gemm_sched_model import (Dram, desc_valid, eff, gemm, make_chain,   # noqa: E402
                              rd_A, rd_B, rd_bias, wr_C)

TC_ROOT = ROOT / 'src/tc/top'
NONE = 0xFFFFFFFF
DST_BASE = dict(A=0, B=1, BIAS=2, DESC=3)


# ============================================================ descriptor layout
def encode(j):
    """16 descriptor words (spec hệ thống mục 5.2); same encoding as the FSM TC."""
    flags = sum(j[key] << bit for bit, key in enumerate(('LAST', 'WAITP', 'REUSE', 'POST', 'RELU')))
    return [j['M'] | j['N'] << 8 | j['K'] << 16, j['A'], j['B'], j['C'],
            j['LDA'] | j['LDB'] << 16, j['LDC'], flags, j['NEXT'], j['BIAS'],
            j['QM0'] & 0xffffffff, j['QSH'], 0, 0, 0, 0, 0]


def place(dram, descs):
    """Write the descriptor chain itself into DRAM, where the DMA will fetch it."""
    for j in descs:
        for w, value in enumerate(encode(j)):
            dram.wr32(j['ADDR'] + 4 * w, value)


class Builder:
    """Lay out one descriptor chain and its matrices in DRAM."""

    def __init__(self, dram, rng, desc_base=0x00001000, data_base=0x00100000):
        self.dram, self.rng = dram, rng
        self.desc = desc_base
        self.free = data_base

    def alloc(self, size, align=64, pad=True):
        base = (self.free + align - 1) // align * align
        self.free = base + size + (64 * self.rng.randint(0, 2) if pad else 64)
        return base

    def build(self, specs):
        """specs: list of dicts with M, N, K and optional POST, RELU, REUSE, WAITP,
        LDA, LDB, LDC, QM0, QSH, RSV, A_at/B_at/C_at/BIAS_at, A_from_prev_C."""
        descs, prev = [], None
        for i, s in enumerate(specs):
            post = int(s.get('POST', 0))
            j = dict(M=s['M'], N=s['N'], K=s['K'], POST=post,
                     RELU=int(s.get('RELU', 0)), REUSE=int(s.get('REUSE', 0)),
                     WAITP=int(s.get('WAITP', 0)), LAST=int(i == len(specs) - 1),
                     QM0=s.get('QM0', 0x40000000), QSH=s.get('QSH', 0),
                     RSV=s.get('RSV', 0), ADDR=self.desc + 64 * i)
            j['LDA'] = s.get('LDA', 0)
            j['LDB'] = s.get('LDB', 0)
            j['LDC'] = s.get('LDC', 0)
            lda, ldb, ldc = eff(j)
            if s.get('A_from_prev_C'):
                j['A'] = prev['C']
                j['LDA'] = eff(prev)[2]
                lda = j['LDA']
            else:
                j['A'] = s.get('A_at', self.alloc(j['M'] * lda))
                for r in range(j['M']):
                    for k in range(j['K']):
                        self.dram.wr8(j['A'] + r * lda + k, self.rng.randint(-128, 127))
            if j['REUSE']:
                j['B'], j['LDB'] = prev['B'], prev['LDB']
            else:
                j['B'] = s.get('B_at', self.alloc(j['K'] * ldb))
                for k in range(j['K']):
                    for n in range(j['N']):
                        self.dram.wr8(j['B'] + k * ldb + n, self.rng.randint(-128, 127))
            j['BIAS'] = s.get('BIAS_at', self.alloc(4 * j['N']))
            for n in range(j['N']):
                self.dram.wr32(j['BIAS'] + 4 * n, self.rng.randint(-3000, 3000))
            j['C'] = s.get('C_at', self.alloc(j['M'] * ldc))
            j['NEXT'] = 0 if j['LAST'] else j['ADDR'] + 64
            descs.append(j)
            prev = j
        self.desc += 64 * len(specs) + 64
        place(self.dram, descs)
        return descs


# ============================================================ reference results
def apply_chain(dram, descs, count):
    """Run the first `count` descriptors sequentially on the DRAM image."""
    last_b = None
    for j in descs[:count]:
        b = last_b if j['REUSE'] else rd_B(dram, j)
        last_b = b
        wr_C(dram, j, gemm(rd_A(dram, j), b, rd_bias(dram, j) if j['POST'] else None, j))


def cfg_result(descs, ptr):
    """(count, code, err_addr) from descriptor validity alone (DSC-03)."""
    if ptr % 64:
        return 0, 1, ptr
    prev, first = None, True
    for d, j in enumerate(descs):
        if not desc_valid(j, first, prev):
            return d, 1, j['ADDR']
        prev, first = (j['K'], j['N']), False
    return len(descs), 0, 0


def task(descs, *, ptr=None, rd_err=NONE, wr_err=NONE, code=None, count=None,
         err_addr=None, ign=(NONE, 0), soft=0):
    """One START. Error injection overrides the configuration-only result."""
    ptr = descs[0]['ADDR'] if ptr is None else ptr
    cnt, cfg_code, cfg_addr = cfg_result(descs, ptr)
    if code is None:
        code, count, err_addr = cfg_code, cnt, cfg_addr
    else:
        err_addr = descs[count]['ADDR'] if err_addr is None else err_addr
    return dict(descs=descs, ptr=ptr, count=count, code=code, err_addr=err_addr,
                rd_err=rd_err, wr_err=wr_err, ign=ign, soft=soft)


# ============================================================ directed cases
def directed():
    rng = random.Random(3001)

    # 001 — smallest job the spec allows to be interesting: one 8x8x8, INT32 output.
    d = Dram(); b = Builder(d, rng)
    yield 'TC_TOP_001', d, [task(b.build([dict(M=8, N=8, K=8)]))]

    # 002 — one full 32x32x32 job with the complete post path and INT8 output.
    d = Dram(); b = Builder(d, rng)
    yield 'TC_TOP_002', d, [task(b.build([dict(M=32, N=32, K=32, POST=1, RELU=1,
                                               QM0=0x6ABCDEF1, QSH=5)]))]

    # 003 — mixed shapes in one chain, output format alternating per job.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=1, N=4, K=4),
                     dict(M=32, N=32, K=32, POST=1),
                     dict(M=7, N=12, K=20, POST=1, RELU=1, QSH=3),
                     dict(M=31, N=8, K=4)])
    yield 'TC_TOP_003', d, [task(chain)]

    # 004 — REUSE_B: four jobs share one B tile, only M changes.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=5, N=12, K=8, POST=1),
                     dict(M=12, N=12, K=8, POST=1, REUSE=1),
                     dict(M=1, N=12, K=8, POST=1, REUSE=1, RELU=1),
                     dict(M=32, N=12, K=8, REUSE=1)])
    yield 'TC_TOP_004', d, [task(chain)]

    # 005 — producer/consumer: job 1 reads the INT8 C of job 0 as its A.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=8, N=8, K=8, POST=1),
                     dict(M=8, N=12, K=8, WAITP=1, A_from_prev_C=True, POST=1),
                     dict(M=8, N=4, K=12, WAITP=1, A_from_prev_C=True)])
    yield 'TC_TOP_005', d, [task(chain)]

    # 006 — explicit strides and rows that cross a 4 KiB page boundary.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=16, N=16, K=16, LDA=28, LDB=28, LDC=76,
                          A_at=0x00200FFC, B_at=0x00202FF4, C_at=0x00204FF8,
                          BIAS_at=0x00206FFC),
                     dict(M=16, N=16, K=16, POST=1, LDA=16, LDB=16, LDC=20,
                          A_at=0x00210FFC, B_at=0x00212FF8, C_at=0x00214FFC,
                          BIAS_at=0x00216FF4)])
    yield 'TC_TOP_006', d, [task(chain)]

    # 007 — invalid descriptor in the middle of a chain, then the same chain fixed.
    d = Dram(); b = Builder(d, rng)
    bad = b.build([dict(M=8, N=8, K=8, POST=1), dict(M=8, N=8, K=8), dict(M=8, N=8, K=8)])
    bad[1]['LDA'] = 6                      # stride below the row length
    place(d, bad)
    good = b.build([dict(M=8, N=8, K=8, POST=1), dict(M=8, N=8, K=8)])
    yield 'TC_TOP_007', d, [task(bad), task(good),
                            task(good, ptr=good[0]['ADDR'] + 4)]

    # 008 — AXI read fault on A of job 1, then a descriptor fetch fault on job 2.
    d = Dram(); b = Builder(d, rng)
    c1 = b.build([dict(M=8, N=8, K=8, POST=1)] * 3)
    c2 = b.build([dict(M=12, N=8, K=8)] * 3)
    yield 'TC_TOP_008', d, [task(c1, rd_err=c1[1]['A'], code=2, count=1),
                            task(c2, rd_err=c2[2]['ADDR'], code=4, count=2)]

    # 009 — AXI write fault while storing C of job 1; that C region is partial.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=8, N=8, K=8), dict(M=8, N=8, K=8), dict(M=8, N=8, K=8)])
    yield 'TC_TOP_009', d, [task(chain, wr_err=chain[1]['C'], code=3, count=1,
                                 ign=(chain[1]['C'], 8 * 4 * 8))]

    # 010 — soft reset inside a long chain, then the same chain to DONE.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=32, N=32, K=32, POST=1)] * 4)
    yield 'TC_TOP_010', d, [task(chain, soft=900), task(chain),
                            task(chain, soft=40), task(chain)]

    # 011 — the same chain started three times: counters and DRAM must repeat.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=9, N=12, K=12, POST=1, RELU=1, QSH=2), dict(M=4, N=4, K=4)])
    yield 'TC_TOP_011', d, [task(chain), task(chain), task(chain)]

    # 012 — tile remainders and the extreme legal dimensions.
    d = Dram(); b = Builder(d, rng)
    chain = b.build([dict(M=1, N=4, K=32, POST=1, QSH=8),
                     dict(M=31, N=4, K=4),
                     dict(M=32, N=4, K=32, POST=1),
                     dict(M=9, N=32, K=4, POST=1, RELU=1),
                     dict(M=17, N=20, K=28)])
    yield 'TC_TOP_012', d, [task(chain)]


# ============================================================ random cases
def shift_chain(descs, image, shift):
    """make_chain always lays a chain out at the same addresses: move one aside."""
    moved = {a + shift: v for a, v in image.b.items()}
    for j in descs:
        for f in ('ADDR', 'A', 'B', 'BIAS', 'C', 'NEXT'):
            if j[f] and not (f == 'B' and j['REUSE'] and j['B'] == 0xDEAD0001):
                j[f] += shift
    out = Dram()
    out.b = moved
    place(out, descs)
    return out.b


def random_cases(seed, count, faults):
    rng = random.Random(seed)
    d = Dram()
    tasks = []
    for i in range(count):
        n = 1 + i % 7
        image = Dram()
        descs = make_chain(rng, n, image)
        place(image, descs)
        d.b.update(shift_chain(descs, image, 0x00400000 * i))
        if faults:
            idx = rng.randrange(n)
            kind = rng.choice(['rd', 'wr', 'fetch'])
            j = descs[idx]
            if kind == 'fetch' and idx > 0:
                tasks.append(task(descs, rd_err=j['ADDR'], code=4, count=idx))
            elif kind == 'wr':
                _, _, ldc = eff(j)
                tasks.append(task(descs, wr_err=j['C'], code=3, count=idx,
                                  ign=(j['C'], j['M'] * ldc)))
            else:
                src = j['A'] if (j['REUSE'] or rng.random() < 0.5) else j['B']
                tasks.append(task(descs, rd_err=src, code=2, count=idx))
        else:
            tasks.append(task(descs))
    return d, tasks


# ============================================================ emit
def emit(name, dram, tasks, out):
    ref = copy.deepcopy(dram)
    meta = dict(format_version=1, generator=Path(__file__).name, tasks=[])
    for t in tasks:
        if not t['soft']:
            apply_chain(ref, t['descs'], t['count'])
        meta['tasks'].append(dict(
            ptr=t['ptr'], jobs=len(t['descs']), count=t['count'], code=t['code'],
            soft=t['soft'],
            dims=[[j['M'], j['N'], j['K'], j['POST']] for j in t['descs']],
            macs=sum(j['M'] * j['N'] * j['K'] for j in t['descs'][:max(t['count'], 1)])))
    folder = out / name
    folder.mkdir(exist_ok=False, parents=True)
    (folder / 'dram.hex').write_text(''.join(
        f'{a:08x} {v:02x}\n' for a, v in sorted(dram.b.items())))
    (folder / 'ref.hex').write_text(''.join(
        f'{a:08x} {v:02x}\n' for a, v in sorted(ref.b.items())))
    (folder / 'stim.txt').write_text(''.join(
        '{ptr:08x} {count:d} {code:d} {err_addr:08x} {rd_err:08x} {wr_err:08x} '
        '{ign0:08x} {ign1:d} {soft:d}\n'.format(ign0=t['ign'][0], ign1=t['ign'][1], **t)
        for t in tasks))
    (folder / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')


def main():
    p = argparse.ArgumentParser(description=__doc__,
                                formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('--out', type=Path, default=TC_ROOT)
    mode = p.add_mutually_exclusive_group(required=True)
    mode.add_argument('--directed', action='store_true')
    mode.add_argument('--seed', type=int)
    p.add_argument('--count', type=int, default=4)
    p.add_argument('--faults', action='store_true', help='inject one AXI fault per chain')
    args = p.parse_args()
    if args.directed:
        for name, dram, tasks in directed():
            emit(name, dram, tasks, args.out)
        return
    if args.count < 1:
        p.error('count must be positive')
    dram, tasks = random_cases(args.seed, args.count, args.faults)
    emit(f'{"fault" if args.faults else "random"}_s{args.seed}', dram, tasks, args.out)


if __name__ == '__main__':
    main()
