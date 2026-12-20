#!/usr/bin/env python3
"""Generate gemm_local_sram testcases (per-cycle port stimulus + expected outputs).

Expected values come from the shared model only:
  * outputs: gemm_sram_model.SramCycle (ports, sub-banks, D-12 port mux, latency 1)
  * cross-check: an independent logical shadow (spec table 4-1 layouts, no sub-bank
    mapping) must agree with every known model lane, until the first D-12 conflict

TC directory format (format_version 1). Line n of both files = TB cycle n.
  stim.txt   one cycle per line, all fields hex, order of gemm_sram_model.CMD_KEYS:
             rst clr dw_v dw_buf dw_bank dw_addr dw_data dr_v dr_bank dr_addr
             cb_a cb_b cb_bias cb_c act a_en a_row a_k b_en b_k b_col bias_en bias_col
             c_en c_fmt c_row c_col c_mask c_data xc
             rst = rst_n low in this cycle; xc = AS-02 conflict intended (D-12 test)
  exp.txt    outputs visible in that cycle, all fields hex:
             a_mask a_data b_mask b_data bias_mask bias_data rvalid dr_mask dr_data
             a/b mask: byte lanes known; bias mask: word lanes known; dr mask: bytes known
  meta.json  seed, generator, cycle and conflict counts

Usage:
  --preset TC_SPM_001 [...] | --preset all   data of directed TCs (tc.sv is hand-written)
  --seed S [--count C] [--cycles N]          random TCs random_s<S> ... random_s<S+C-1>
"""
import argparse
import json
from pathlib import Path
import random
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'model'))
import gemm_sram_model as sm                        # noqa: E402

TC_ROOT = ROOT / 'src/tc/unit/local_sram'
DATA_FILES = ('stim.txt', 'exp.txt', 'meta.json')
PRESET_SEED_BASE = 2000      # data seed of TC_SPM_0nn = base + nn
BUF_ID = dict(A=0, B=1, BIAS=2)


# =============================================================================
# Port operations (one cycle of one port) and the stimulus builder
# =============================================================================
def dw(buf, bank, addr, data):
    return dict(dw_v=1, dw_buf=BUF_ID[buf], dw_bank=bank, dw_addr=addr, dw_data=data)


def dr(bank, addr):
    return dict(dr_v=1, dr_bank=bank, dr_addr=addr)


def a_rd(row, k):
    return dict(a_en=1, a_row=row, a_k=k)


def b_rd(k, col):
    return dict(b_en=1, b_k=k, b_col=col)


def bias_rd(col):
    return dict(bias_en=1, bias_col=col)


def c_wr(fmt, row, col, mask, vals):
    """vals: 8 elements (INT32 words or INT8 bytes), packed as spec table 3-1."""
    w = 32 if fmt == 0 else 8
    data = sum((v & ((1 << w) - 1)) << (w * c) for c, v in enumerate(vals))
    return dict(c_en=1, c_fmt=fmt, c_row=row, c_col=col, c_mask=mask, c_data=data)


class Stim:
    def __init__(self, rng):
        self.rng = rng
        self.cmds = []
        self.ctx = dict(cb_a=0, cb_b=0, cb_bias=0, cb_c=0, act=0)

    def set(self, **ctx):
        self.ctx.update(ctx)

    def cyc(self, **f):
        c = sm.idle_cmd(**self.ctx)
        c.update(f)
        self.cmds.append(c)

    def idle(self, n=1, **f):
        for _ in range(n):
            self.cyc(**f)

    def par(self, *streams):
        """Run port streams side by side, one op per stream per cycle."""
        for i in range(max(len(s) for s in streams)):
            f = {}
            for s in streams:
                if i < len(s) and s[i]:
                    assert not set(f) & set(s[i]), 'two ops on one port'
                    f.update(s[i])
            self.cyc(**f)

    # ---- common data helpers
    def w32(self):
        return self.rng.getrandbits(32)

    def row_vals(self, fmt):
        return [self.rng.getrandbits(32 if fmt == 0 else 8) for _ in range(8)]


def fill_ab_bias(s, bank, bufs=('A', 'B', 'BIAS')):
    """DMA writes of every word of the given buffers in one bank."""
    ops = []
    for buf in bufs:
        n = 32 if buf == 'BIAS' else 256
        ops += [dw(buf, bank, a, s.w32()) for a in range(n)]
    return ops


def fill_c32(s):
    """VPU INT32 row writes of all 32 x 4 segments, full mask (comp bank from context)."""
    return [c_wr(0, i, j0, 0xFF, s.row_vals(0)) for i in range(32) for j0 in (0, 8, 16, 24)]


def all_a_reads():
    return [a_rd(i0, k) for i0 in (0, 8, 16, 24) for k in range(32)]


def all_b_reads():
    return [b_rd(k, j0) for k in range(32) for j0 in (0, 8, 16, 24)]


# =============================================================================
# Directed scenarios (vplan section 3). Each returns a Stim.
# =============================================================================
def tc_001(s):
    """Basic: load A, B, BIAS (8 x 8 x 8) into bank 0, read vectors, write C, read C back."""
    s.set(act=0)
    s.par([dw('A', 0, (i << 3) | kw, s.w32()) for i in range(8) for kw in range(2)] +
          [dw('B', 0, (k << 3) | jw, s.w32()) for k in range(8) for jw in range(2)] +
          [dw('BIAS', 0, j, s.w32()) for j in range(8)])
    s.idle(2)
    s.set(act=1)
    s.par([a_rd(0, k) for k in range(8)], [b_rd(k, 0) for k in range(8)], [bias_rd(0)],
          [c_wr(0, i, 0, 0xFF, s.row_vals(0)) for i in range(8)])
    s.set(act=0)
    s.idle(2)
    s.par([dr(0, (i << 5) | j) for i in range(8) for j in range(8)])
    s.idle(2)


def tc_002(s):
    """Full A/B/BIAS map: every word of both banks, every vector read of both banks."""
    s.set(act=0)
    s.par(fill_ab_bias(s, 0) + fill_ab_bias(s, 1))
    for bank in (0, 1):
        s.set(act=0)
        s.idle(2)
        s.set(act=1, cb_a=bank, cb_b=bank, cb_bias=bank)
        s.par(all_a_reads(), all_b_reads(), [bias_rd(j0) for j0 in (0, 8, 16, 24)])
    s.set(act=0)
    s.idle(2)


def tc_003(s):
    """Full C map, INT32: every row segment of both banks, then every DMA word read."""
    for bank in (0, 1):
        s.set(act=1, cb_c=bank)
        s.par(fill_c32(s))
        s.set(act=0)
        s.idle(1)
        s.par([dr(bank, a) for a in range(1024)])
        s.idle(2)


def tc_004(s):
    """C byte enables: INT8 rows with random masks over an INT32 background, INT32
    partial masks, empty masks; bank 1 INT8 on unwritten words."""
    rng = s.rng
    s.set(act=1, cb_c=0)
    s.par(fill_c32(s))
    segs = [(i, j0) for i in range(32) for j0 in (0, 8, 16, 24)]
    masks = [0x00, 0xFF, 0x0F, 0xF0, 0x01, 0x80, 0x5A] + [rng.getrandbits(8) for _ in range(len(segs) - 7)]
    s.par([c_wr(1, i, j0, m, s.row_vals(1)) for (i, j0), m in zip(segs, masks)])
    s.par([c_wr(0, i, j0, rng.getrandbits(8), s.row_vals(0)) for i in range(8, 32) for j0 in (0, 8, 16, 24)] +
          [c_wr(0, 9, 8, 0x00, s.row_vals(0))])
    s.set(act=0)
    s.idle(1)
    s.set(act=1, cb_c=1)
    s.par([c_wr(1, i, j0, rng.getrandbits(8), s.row_vals(1)) for i in range(32) for j0 in (0, 8, 16, 24)])
    s.set(act=0)
    s.idle(1)
    s.par([dr(0, a) for a in range(1024)] + [dr(1, a) for a in range(256)])
    s.idle(2)


def tc_005(s):
    """Ping-pong: all six ports every cycle, compute on one bank, DMA on the other; then swap."""
    rng = s.rng
    s.set(act=0)
    s.par(fill_ab_bias(s, 0))
    s.set(act=1, cb_c=1)
    s.par(fill_c32(s))
    for cb in (0, 1):
        s.set(act=0)
        s.idle(1)
        s.set(act=1, cb_a=cb, cb_b=cb, cb_bias=cb, cb_c=cb)
        n = 544
        fmt = cb                                    # INT32 in phase 0, INT8 in phase 1
        s.par(fill_ab_bias(s, 1 - cb),
              [dr(1 - cb, a) for a in rng.sample(range(1024), n)],
              [a_rd(rng.choice((0, 8, 16, 24)), rng.randrange(32)) for _ in range(n)],
              [b_rd(rng.randrange(32), rng.choice((0, 8, 16, 24))) for _ in range(n)],
              [bias_rd(rng.choice((0, 8, 16, 24))) for _ in range(n)],
              [c_wr(fmt, rng.randrange(32), rng.choice((0, 8, 16, 24)), 0xFF, s.row_vals(fmt))
               for _ in range(n)])
    s.set(act=0)
    s.idle(2)


def tc_006(s):
    """Back-to-back timing: write at t, read at t + 1; write-write; read pipelines."""
    rng = s.rng
    s.set(act=0)
    s.par(fill_ab_bias(s, 0))
    # DMA write at t (act = 0), compute read of the same word at t + 1
    for _ in range(16):
        i, k = rng.randrange(32), rng.randrange(32)
        s.set(act=0); s.cyc(**dw('A', 0, (i << 3) | (k >> 2), s.w32()))
        s.set(act=1); s.cyc(**a_rd(i & ~7, k))
        k, j = rng.randrange(32), rng.randrange(32)
        s.set(act=0); s.cyc(**dw('B', 0, (k << 3) | (j >> 2), s.w32()))
        s.set(act=1); s.cyc(**b_rd(k, j & ~7))
        j = rng.randrange(32)
        s.set(act=0); s.cyc(**dw('BIAS', 0, j, s.w32()))
        s.set(act=1); s.cyc(**bias_rd(j & ~7))
    # two DMA writes to one word, then read: last wins
    s.set(act=0)
    s.cyc(**dw('A', 0, 0x15, 0x11111111))
    s.cyc(**dw('A', 0, 0x15, 0x22222222))
    s.set(act=1)
    s.cyc(**a_rd(0, 20))
    # byte select pipeline: k[1:0] changes every cycle; B/BIAS column changes every cycle
    s.par([a_rd(8 * (n % 4), n) for n in range(32)], [b_rd(n, 8 * (n % 4)) for n in range(32)],
          [bias_rd(8 * (n % 4)) for n in range(32)])
    # compute bank changes in the cycle right after a read (act = 0 there): the data
    # must still come from the bank of the read cycle
    s.set(act=0)
    s.par(fill_ab_bias(s, 1))
    for n in range(16):
        bank = n % 2
        s.set(act=1, cb_a=bank, cb_b=bank, cb_bias=bank)
        s.cyc(**a_rd(8 * (n % 4), n), **b_rd(n, 8 * (n % 4)), **bias_rd(8 * (n % 4)))
        s.set(act=0, cb_a=1 - bank, cb_b=1 - bank, cb_bias=1 - bank)
        s.cyc()
    s.set(cb_a=0, cb_b=0, cb_bias=0)
    # VPU write C at t (act = 1), DMA read of the same word at t + 1 (act = 0)
    for n in range(16):
        fmt, i, j0 = n % 2, rng.randrange(32), rng.choice((0, 8, 16, 24))
        s.set(act=1, cb_c=0); s.cyc(**c_wr(fmt, i, j0, 0xFF, s.row_vals(fmt)))
        a = ((i << 5) | (j0 + rng.randrange(8))) if fmt == 0 else ((i << 3) | (j0 >> 2) | rng.randrange(2))
        s.set(act=0); s.cyc(**dr(0, a))
    # two VPU writes to one segment (INT32 then INT8 on the same words), then read
    s.set(act=1, cb_c=1)
    s.cyc(**c_wr(0, 0, 0, 0xFF, s.row_vals(0)))
    s.cyc(**c_wr(1, 0, 0, 0x3C, s.row_vals(1)))
    s.set(act=0)
    s.par([dr(1, a) for a in range(8)])
    # DMA read pipeline: bank and sub-bank change every cycle, back-to-back
    s.par([dr(n % 2, (n * 37) % 1024) for n in range(64)])
    s.idle(2)


def tc_007(s):
    """Bank sharing rules: BIAS DMA write into the compute bank while bias reads are off
    (POST_EN = 0, allowed); same bank number in different buffers is independent."""
    rng = s.rng
    s.set(act=0)
    s.par(fill_ab_bias(s, 0, ('A', 'B')) + fill_ab_bias(s, 1, ('A', 'B', 'BIAS')))
    # job with POST_EN = 0 on bank 0: DMA loads BIAS bank 0 (= cb_bias) for the next job
    s.set(act=1, cb_a=0, cb_b=0, cb_bias=0, cb_c=0)
    s.par([dw('BIAS', 0, j, s.w32()) for j in range(32)],
          [a_rd(8 * (n % 4), n % 32) for n in range(32)], [b_rd(n % 32, 8 * (n % 4)) for n in range(32)],
          [c_wr(0, n, 0, 0xFF, s.row_vals(0)) for n in range(32)])
    # next job uses that BIAS bank; DMA writes A bank 1 while B compute bank is 1
    s.set(act=0)
    s.idle(1)
    s.set(act=1, cb_a=0, cb_b=1, cb_bias=0, cb_c=0)
    s.par([dw('A', 1, a, s.w32()) for a in range(64)],
          [bias_rd(8 * (n % 4)) for n in range(64)], [b_rd(n % 32, 8 * (n % 4)) for n in range(64)])
    s.set(act=0)
    s.idle(1)
    s.set(act=1, cb_a=0, cb_b=0, cb_bias=1, cb_c=1)
    s.par([dw('B', 1, a, s.w32()) for a in range(64)], [a_rd(8 * (n % 4), n % 32) for n in range(64)],
          [dr(0, (n << 5) | rng.randrange(8)) for n in range(32)])
    # read back what DMA wrote while the other buffer was computing on the same bank number
    s.set(act=0)
    s.idle(1)
    s.set(act=1, cb_a=1, cb_b=1, cb_bias=1, cb_c=1)
    s.par([a_rd(i0, k) for i0 in (0, 8) for k in range(32)], [b_rd(k, j0) for k in range(16) for j0 in (0, 8, 16, 24)])
    s.set(act=0)
    s.idle(2)


def tc_008(s):
    """D-12: DMA and compute on the same bank while COMPUTE (AS-02 expected, xc = 1).
    DMA wins on the shared sub-bank: DMA write lands, DMA read returns the old word,
    the compute write to that sub-bank is lost, compute read lanes there are unknown."""
    s.set(act=0)
    s.par(fill_ab_bias(s, 0))
    s.set(act=1, cb_c=0)
    s.par(fill_c32(s))
    s.set(act=0)
    s.idle(1)
    s.set(act=1, cb_a=0, cb_b=0, cb_bias=0, cb_c=0)
    x = dict(xc=1)
    s.cyc(**a_rd(8, 5), **dw('A', 0, (11 << 3) | 1, 0xA5A5A5A5), **x)          # sub-bank 3 shared
    s.cyc(**b_rd(4, 16), **dw('B', 0, (4 << 3) | 5, 0xB6B6B6B6), **x)          # sub-bank 1 shared
    s.cyc(**bias_rd(24), **dw('BIAS', 0, 30, 0xC7C7C7C7), **x)                 # sub-bank 6 shared
    s.cyc(**c_wr(0, 3, 8, 0xFF, s.row_vals(0)), **dr(0, (3 << 5) | 13), **x)   # INT32, sub-bank 5
    s.cyc(**c_wr(1, 2, 16, 0xFF, s.row_vals(1)), **dr(0, (2 << 3) | 5), **x)   # INT8, sub-bank 5
    s.cyc(**c_wr(1, 6, 0, 0xFF, s.row_vals(1)), **dr(0, 7), **x)               # INT8 subs 0,1; DMA sub 7: bank only
    s.cyc(**dw('A', 0, 0x42, 0x0BADF00D), **x)                                 # no A read: bank only
    s.cyc(**c_wr(0, 1, 0, 0x7F, s.row_vals(0)), **dr(0, (1 << 5) | 7), **x)    # mask[7] = 0: bank only
    s.set(act=0)
    s.idle(1)
    # read back the conflict targets
    s.set(act=1)
    s.par([a_rd(8, 4), a_rd(8, 5), a_rd(8, 9)], [b_rd(4, 16)], [bias_rd(24)])
    s.set(act=0)
    s.idle(1)
    s.par([dr(0, (3 << 5) | j) for j in range(8, 16)] + [dr(0, (2 << 3) | w) for w in range(4, 6)] +
          [dr(0, (6 << 3) | w) for w in range(2)] + [dr(0, 7), dr(0, (1 << 5) | 7)])
    s.idle(2)


def tc_009(s):
    """Soft clear and reset: o_dr_rvalid cleared, RAM content and compute reads unaffected."""
    rng = s.rng
    s.set(act=0)
    s.par(fill_ab_bias(s, 0, ('A',)) + [dw('BIAS', 0, j, s.w32()) for j in range(32)])
    s.set(act=1, cb_c=0)
    s.par([c_wr(0, i, j0, 0xFF, s.row_vals(0)) for i in range(4) for j0 in (0, 8, 16, 24)])
    s.set(act=0)
    s.idle(1)
    # back-to-back DMA reads with soft clear at different positions
    for n in range(24):
        s.cyc(**dr(0, rng.randrange(128)), clr=int(n in (3, 4, 9, 15, 16, 17)))
    s.cyc(clr=1)                                    # clear with no read pending
    s.idle(1)
    # soft clear while the compute side reads: data still returned
    s.set(act=1)
    s.par([a_rd(8 * (n % 4), n) for n in range(8)], [bias_rd(8 * (n % 4)) for n in range(8)])
    s.cyc(**a_rd(16, 9), clr=1)
    s.cyc(**bias_rd(16), clr=1)
    s.set(act=0)
    s.idle(1)
    # reset while rvalid = 1 and while reads are requested; content survives
    s.par([dr(0, a) for a in range(4)])
    s.idle(1, rst=1, **dr(0, 5))
    s.idle(2, rst=1, **dr(0, 6))
    s.par([dr(0, a) for a in range(128)])
    s.set(act=1)
    s.par([a_rd(i0, k) for i0 in (0, 8, 16, 24) for k in range(32)], [bias_rd(j0) for j0 in (0, 8, 16, 24)])
    s.set(act=0)
    s.idle(1)
    # reset of one cycle right after a read
    s.cyc(**dr(0, 33))
    s.idle(1, rst=1)
    s.par([dr(0, a) for a in range(30, 36)])
    s.idle(2)


PRESETS = {'TC_SPM_%03d' % (n + 1): f for n, f in
           enumerate((tc_001, tc_002, tc_003, tc_004, tc_005, tc_006, tc_007, tc_008, tc_009))}


# =============================================================================
# Random traffic (legal schedule, no conflict)
# =============================================================================
def gen_random_stim(s, n_cycles, clr_prob, rst_period):
    rng = s.rng
    s.set(act=0)
    s.par(fill_ab_bias(s, 0) + fill_ab_bias(s, 1))
    for bank in (0, 1):
        s.set(act=0)
        s.idle(1)
        s.set(act=1, cb_c=bank)
        s.par(fill_c32(s))
    start = len(s.cmds)
    while len(s.cmds) - start < n_cycles:
        act = rng.random() < 0.8
        cb = dict(cb_a=rng.randrange(2), cb_b=rng.randrange(2), cb_bias=rng.randrange(2), cb_c=rng.randrange(2))
        post_en = rng.random() < 0.6
        fmt = int(post_en)
        s.set(act=0, **cb)                          # comp banks change only while idle,
        s.idle(1)                                   # right after the last read of a phase
        s.set(act=int(act))
        for _ in range(rng.randint(5, 150)):
            f = {}
            if act:
                if rng.random() < 0.7:
                    f.update(a_rd(8 * rng.randrange(4), rng.randrange(32)))
                    f.update(b_rd(rng.randrange(32), 8 * rng.randrange(4)))
                if post_en and rng.random() < 0.6:
                    f.update(bias_rd(8 * rng.randrange(4)))
                if rng.random() < 0.6:
                    m = rng.choice((0xFF, 0xFF, 0xFF, rng.getrandbits(8), 0x00))
                    f.update(c_wr(fmt, rng.randrange(32), 8 * rng.randrange(4), m, s.row_vals(fmt)))
            if rng.random() < 0.6:
                buf = rng.choice(('A', 'B', 'BIAS'))
                if not act or (buf == 'BIAS' and not post_en):
                    bank = rng.randrange(2)
                else:
                    bank = 1 - cb[{'A': 'cb_a', 'B': 'cb_b', 'BIAS': 'cb_bias'}[buf]]
                f.update(dw(buf, bank, rng.randrange(32 if buf == 'BIAS' else 256), s.w32()))
            if rng.random() < 0.6:
                f.update(dr((1 - cb['cb_c']) if act else rng.randrange(2), rng.randrange(1024)))
            if rng.random() < clr_prob:
                f['clr'] = 1
            s.cyc(**f)
        if rng.random() < 77 / max(rst_period, 1):    # about one reset per rst_period cycles
            s.set(act=0)
            for _ in range(rng.randint(1, 3)):
                s.cyc(rst=1, **(dr(rng.randrange(2), rng.randrange(1024)) if rng.random() < 0.5 else {}))
    s.set(act=0)
    s.idle(2)


# =============================================================================
# Checks, expected stream and files
# =============================================================================
def legal(c, prev, n):
    """Spec AS-01, AS-03, AS-04, AS-06 and stable compute banks while active."""
    where = 'cycle %d' % n
    assert not c['dw_v'] or (c['dw_buf'] in (0, 1) and c['dw_addr'] < 256) or \
        (c['dw_buf'] == 2 and c['dw_addr'] < 32), 'AS-01 ' + where
    assert c['act'] or not (c['a_en'] or c['b_en'] or c['bias_en'] or c['c_en']), 'AS-03 ' + where
    for en, v in (('a_en', 'a_row'), ('b_en', 'b_col'), ('bias_en', 'bias_col'), ('c_en', 'c_col')):
        assert not c[en] or c[v] % 8 == 0, 'AS-04 ' + where
    assert not (c['c_en'] and c['c_fmt']) or c['c_data'] >> 64 == 0, 'AS-06 ' + where
    if prev is not None and prev['act'] and c['act']:
        assert all(prev[k] == c[k] for k in ('cb_a', 'cb_b', 'cb_bias', 'cb_c')), 'bank change ' + where
    sub, bank = sm.as02_conflict(c)
    assert bool(c['act'] and (sub or bank)) == bool(c['xc']), 'xc flag ' + where
    assert not c['rst'] or not (c['act'] or c['dw_v'] or c['clr']), 'reset cycle not idle ' + where


class Shadow:
    """Logical contents per spec table 4-1 (no sub-bank mapping), for the cross-check."""
    def __init__(self):
        self.m = {}

    def get(self, buf, bank, a):
        return self.m.get((buf, bank, a), [None] * 4)

    def expect(self, c):
        a = b = bias = d = None
        if c['a_en']:
            a = [self.get('A', c['cb_a'], ((c['a_row'] + r) << 3) | (c['a_k'] >> 2))[c['a_k'] & 3] for r in range(8)]
        if c['b_en']:
            b = [self.get('B', c['cb_b'], (c['b_k'] << 3) | ((c['b_col'] + j) >> 2))[(c['b_col'] + j) & 3]
                 for j in range(8)]
        if c['bias_en']:
            bias = [sm.bytes_word(self.get('BIAS', c['cb_bias'], c['bias_col'] + j)) for j in range(8)]
        if c['dr_v']:
            d = list(self.get('C', c['dr_bank'], c['dr_addr']))
        return dict(a=a, b=b, bias=bias, dr=d)

    def apply(self, c):
        if c['dw_v']:
            self.m[(sm.DW_BUF[c['dw_buf']], c['dw_bank'], c['dw_addr'])] = sm.word_bytes(c['dw_data'])
        if c['c_en']:
            for j in range(8):
                if not (c['c_mask'] >> j) & 1:
                    continue
                col = c['c_col'] + j
                if c['c_fmt'] == 0:
                    self.m[('C', c['cb_c'], (c['c_row'] << 5) | col)] = sm.word_bytes((c['c_data'] >> (32 * j)) & 0xFFFFFFFF)
                else:
                    key = ('C', c['cb_c'], (c['c_row'] << 3) | (col >> 2))
                    w = list(self.get(*key))
                    w[col & 3] = (c['c_data'] >> (8 * j)) & 0xFF
                    self.m[key] = w


def lanes(vals, width):
    """(mask, data) of a lane list; None lanes masked off with data 0."""
    if vals is None:
        return 0, 0
    m = d = 0
    for i, v in enumerate(vals):
        if v is not None:
            m |= 1 << i
            d |= v << (width * i)
    return m, d


def run_model(cmds):
    model, shadow = sm.SramCycle(), Shadow()
    pend, exp, xc_seen = None, [], False
    prev = None
    for n, c in enumerate(cmds):
        legal(c, prev, n)
        prev = c
        o = model.step(c)
        if pend is not None and not xc_seen:               # cross-check outputs of the last cycle
            for key in ('a', 'b', 'bias', 'dr'):
                mv, sv = o[key], pend[key]
                if key == 'dr' and not o['rvalid']:
                    continue
                if mv is None:
                    assert sv is None, 'model/shadow request mismatch %s cycle %d' % (key, n)
                    continue
                assert len(mv) == len(sv) and all(x == y for x, y in zip(mv, sv)), \
                    'model/shadow mismatch %s cycle %d: %s %s' % (key, n, mv, sv)
        xc_seen = xc_seen or bool(c['xc'])
        pend = shadow.expect(c)
        shadow.apply(c)
        am, ad = lanes(o['a'], 8)
        bm, bd = lanes(o['b'], 8)
        cm, cd = lanes(o['bias'], 32)
        dm, dd = lanes(o['dr'], 8)
        exp.append((am, ad, bm, bd, cm, cd, o['rvalid'], dm, dd))
    return exp


def write_tc(out, cmds, meta, force):
    out.mkdir(parents=True, exist_ok=True)
    if not force and any((out / f).exists() for f in DATA_FILES):
        sys.exit('%s exists; use --force to overwrite the data files' % out)
    exp = run_model(cmds)
    with open(out / 'stim.txt', 'w') as f:
        f.write('# ' + ' '.join(sm.CMD_KEYS) + '\n')
        for c in cmds:
            f.write(' '.join('%x' % c[k] for k in sm.CMD_KEYS) + '\n')
    with open(out / 'exp.txt', 'w') as f:
        f.write('# a_mask a_data b_mask b_data bias_mask bias_data rvalid dr_mask dr_data\n')
        for e in exp:
            f.write(' '.join('%x' % v for v in e) + '\n')
    meta.update(format_version=1, generator='model/gen/gen_local_sram_tc.py',
                model='model/gemm_sram_model.py', cycles=len(cmds),
                xc_cycles=sum(c['xc'] for c in cmds), clr_cycles=sum(c['clr'] for c in cmds),
                rst_cycles=sum(c['rst'] for c in cmds))
    (out / 'meta.json').write_text(json.dumps(meta, indent=2) + '\n')
    print('%-14s cycles=%5d xc=%d clr=%d rst=%d' % (out.name, meta['cycles'], meta['xc_cycles'],
                                                     meta['clr_cycles'], meta['rst_cycles']))


def gen_preset(name, force):
    seed = PRESET_SEED_BASE + int(name[-3:])
    s = Stim(random.Random(seed))
    PRESETS[name](s)
    write_tc(TC_ROOT / name, s.cmds, dict(tc=name, kind='directed', data_seed=seed), force)


def gen_random(seed, n_cycles, clr_prob, rst_period, out_root, force):
    s = Stim(random.Random(seed))
    gen_random_stim(s, n_cycles, clr_prob, rst_period)
    name = 'random_s%d' % seed
    write_tc(out_root / name, s.cmds, dict(tc=name, kind='random', data_seed=seed, clr_prob=clr_prob), force)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--preset', nargs='+', help="directed TC IDs, or 'all'")
    ap.add_argument('--seed', type=int, help='first data seed of random TCs')
    ap.add_argument('--count', type=int, default=1, help='consecutive data seeds')
    ap.add_argument('--cycles', type=int, default=2000, help='random cycles after the prefill')
    ap.add_argument('--clr-prob', type=float, default=0.02, help='soft clear probability per cycle')
    ap.add_argument('--rst-period', type=int, default=1500, help='mean cycles between resets (rough)')
    ap.add_argument('--out', type=Path, default=TC_ROOT, help='output root for random TCs')
    ap.add_argument('--force', action='store_true', help='overwrite existing data files (keeps tc.sv)')
    args = ap.parse_args()
    if not args.preset and args.seed is None:
        ap.error('give --preset or --seed')
    if args.preset:
        names = sorted(PRESETS) if args.preset == ['all'] else args.preset
        for name in names:
            if name not in PRESETS:
                ap.error('unknown preset %s' % name)
            gen_preset(name, args.force)
    if args.seed is not None:
        for sd in range(args.seed, args.seed + args.count):
            gen_random(sd, args.cycles, args.clr_prob, args.rst_period, args.out, args.force)


if __name__ == '__main__':
    main()
