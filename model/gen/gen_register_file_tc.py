#!/usr/bin/env python3
"""Generate corner-biased randomized Register File unit testcases (stim.txt + meta.json).

Derived strictly from docs/modules/register_file/latex/main.tex (spec baseline v1.0)
and docs/verification/register_file_vplan.md (no RTL or gemm_regfile_model.py dependency).
The generator only chooses stimulus; expected values come from the TB scoreboard/model
(src/tb/unit/register_file/default_tc/tc.sv).

Run via:
  out=$(mktemp -d)
  make gen-tc GEN=model/gen/gen_register_file_tc.py GEN_ARGS="--seed 101 --count 3 --vectors 200 --out $out"
"""
import argparse
import json
from pathlib import Path
import random

ROOT = Path(__file__).resolve().parents[2]

# Spec register map (offsets inside the 4 KiB window, base 0x6000_0000)
OFF_CTRL, OFF_STATUS, OFF_HW_CFG = 0x00, 0x04, 0x28
OFF_PERF = [0x2C, 0x30, 0x34, 0x38]
OFF_DESC_PTR, OFF_ERR_ADDR, OFF_DONE_CNT = 0x40, 0x44, 0x48
READ_ONLY = [OFF_STATUS, OFF_HW_CFG, *OFF_PERF, OFF_ERR_ADDR, OFF_DONE_CNT]
RESERVED = [0x08, 0x0C, 0x10, 0x14, 0x18, 0x1C, 0x20, 0x24, 0x3C]
ALL_READ = [OFF_CTRL, OFF_STATUS, OFF_HW_CFG, *OFF_PERF, OFF_DESC_PTR, OFF_ERR_ADDR, OFF_DONE_CNT,
            *RESERVED]

CORNER_DATA = [0x0000_0000, 0xFFFF_FFFF, 0xFFFF_FFC0, 0x0000_003F, 0xAAAA_AAAA, 0x5555_5555,
               0x8000_0000, 0x0000_0001]
CORNER_STRB = [0x0, 0x1, 0x2, 0x4, 0x8, 0x3, 0xC, 0xF]
CORNER_HI = [0x00000, 0x60000, 0xFFFFF]          # addr[31:12]: only addr[11:2] is decoded
NEAR_SAT = [0xFFFF_FFFF, 0xFFFF_FFFE, 0xFFFF_FFF8, 0xFFFF_FFF0, 0xFFFF_FF00]
ERR_CODES = [1, 2, 3, 4]


def pick_data(rng):
    return rng.choice(CORNER_DATA) if rng.random() < 0.30 else rng.getrandbits(32)


def pick_strb(rng):
    r = rng.random()
    if r < 0.60:
        return 0xF
    if r < 0.85:
        return rng.choice(CORNER_STRB)
    return rng.getrandbits(4)


def pick_hi(rng):
    return rng.choice(CORNER_HI) if rng.random() < 0.50 else rng.getrandbits(20)


def pick_dly(rng, hi):
    """0 most of the time (back-to-back), otherwise up to hi cycles."""
    return 0 if rng.random() < 0.40 else rng.randint(1, hi)


def axi_timing(rng):
    """aw_dly w_dly b_stall b_pre: AW/W skew 0..3 in both orders, bready late 0..6 or early."""
    return pick_dly(rng, 3), pick_dly(rng, 3), pick_dly(rng, 6), rng.randint(0, 1)


def pick_ctrl(rng, busy):
    """CTRL value: mostly START, some SOFT_RESET, both bits (SOFT_RESET wins), 0, reserved bits."""
    sel = rng.random()
    if sel < (0.40 if busy else 0.55):
        return 0x0000_0004
    if sel < 0.70:
        return 0x0000_0002
    if sel < 0.75:
        return 0x0000_0006
    if sel < 0.82:
        return 0x0000_0000
    return rng.getrandbits(32) & ~0x2


def gen_one(rng, vectors):
    lines = []
    busy = False

    for _ in range(vectors):
        if busy:
            kind = rng.choices(
                ['WR_PTR', 'WR_CTRL', 'WR_RO', 'RD', 'PHASE', 'DONE', 'ERR', 'INPUTS', 'PERF_PRE',
                 'RST', 'IDLE'],
                weights=[8, 10, 4, 22, 22, 9, 7, 4, 5, 1, 4], k=1)[0]
        else:
            kind = rng.choices(
                ['WR_PTR', 'WR_CTRL', 'WR_RO', 'RD', 'PHASE', 'INPUTS', 'RST', 'IDLE'],
                weights=[16, 26, 8, 30, 5, 6, 2, 5], k=1)[0]

        if kind == 'WR_PTR':
            data, strb = pick_data(rng), pick_strb(rng)
            aw, w, bs, bp = axi_timing(rng)
            lines.append(f'WR_PTR {data:08x} {strb:x} {aw} {w} {bs} {bp} {pick_hi(rng):05x} '
                         f'{rng.randint(0, 3)}\n')

        elif kind == 'WR_CTRL':
            data = pick_ctrl(rng, busy)
            strb = 0xF if rng.random() < 0.80 else pick_strb(rng)
            aw, w, bs, bp = axi_timing(rng)
            sr_cyc = rng.randint(1, 4)
            sr_rd = 1 if rng.random() < 0.50 else 0     # read STATUS while i_soft_busy = 1
            lines.append(f'WR_CTRL {data:08x} {strb:x} {aw} {w} {bs} {bp} {sr_cyc} {sr_rd}\n')
            if strb & 0x1:
                if data & 0x2:
                    busy = False                        # SOFT_RESET wins over START
                elif data & 0x4:
                    busy = True                         # START (ignored if already busy)

        elif kind == 'WR_RO':
            off = rng.choice(READ_ONLY) if rng.random() < 0.60 else (
                rng.choice(RESERVED) if rng.random() < 0.50 else 4 * rng.randint(0x13, 0x3FF))
            data, strb = pick_data(rng), pick_strb(rng)
            aw, w, bs, bp = axi_timing(rng)
            lines.append(f'WR_RO {off:03x} {pick_hi(rng):05x} {data:08x} {strb:x} {aw} {w} {bs} {bp}\n')

        elif kind == 'RD':
            r = rng.random()
            if r < 0.35:
                off = OFF_STATUS
            elif r < 0.85:
                off = rng.choice(ALL_READ)
            else:
                off = 4 * rng.randint(0x13, 0x3FF)       # outside the map: reads 0
            lines.append(f'RD {off:03x} {pick_hi(rng):05x} {rng.randint(0, 3)} {pick_dly(rng, 3)} '
                         f'{pick_dly(rng, 6)} {rng.randint(0, 1)}\n')

        elif kind == 'PHASE':
            ncyc = rng.randint(1, 10)
            bits = rng.getrandbits(3 * ncyc)
            lines.append(f'PHASE {ncyc} {bits:08x}\n')

        elif kind in ('DONE', 'ERR'):
            ea = rng.choice(CORNER_DATA) if rng.random() < 0.30 else rng.getrandbits(32)
            dc = rng.randint(0, 64) if rng.random() < 0.70 else rng.getrandbits(32)
            if kind == 'DONE':
                lines.append(f'DONE {ea:08x} {dc:08x}\n')
            else:
                lines.append(f'ERR {rng.choice(ERR_CODES)} {ea:08x} {dc:08x}\n')
            busy = False

        elif kind == 'INPUTS':
            lines.append(f'INPUTS {pick_data(rng):08x} {rng.getrandbits(32):08x}\n')

        elif kind == 'PERF_PRE':
            vals = [rng.choice(NEAR_SAT) if rng.random() < 0.70 else rng.getrandbits(32)
                    for _ in range(4)]
            lines.append('PERF_PRE ' + ' '.join(f'{v:08x}' for v in vals) + '\n')
            # Saturation scenario: dense phases right after the preload, finish the job, then read all
            # four PERF counters while idle so a missing saturation is observable before a new START.
            ncyc = rng.randint(4, 10)
            bits = 0
            for i in range(3 * ncyc):
                bits |= (1 if rng.random() < 0.80 else 0) << i
            lines.append(f'PHASE {ncyc} {bits:08x}\n')
            lines.append(f'DONE {rng.getrandbits(32):08x} {rng.randint(0, 64):08x}\n')
            busy = False
            for off in OFF_PERF:
                lines.append(f'RD {off:03x} {pick_hi(rng):05x} 0 {pick_dly(rng, 3)} {pick_dly(rng, 6)} '
                             f'{rng.randint(0, 1)}\n')

        elif kind == 'RST':
            lines.append(f'RST {rng.randint(1, 3)}\n')
            busy = False

        else:  # IDLE
            lines.append(f'IDLE {rng.randint(1, 5)}\n')

    return lines


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--seed', type=int, required=True, help='first data seed')
    ap.add_argument('--count', type=int, default=1, help='consecutive data seeds')
    ap.add_argument('--vectors', type=int, default=200, help='random choices per TC (PERF_PRE adds six commands)')
    ap.add_argument('--out', type=Path, default=ROOT / 'src/tc/unit/register_file')
    args = ap.parse_args()
    if args.seed < 1 or args.count < 1 or not 1 <= args.vectors <= 2000:
        ap.error('seed/count >= 1; vectors in 1..2000')

    for seed in range(args.seed, args.seed + args.count):
        rng = random.Random(seed)
        out = args.out / f'random_s{seed}'
        out.mkdir(parents=True, exist_ok=False)
        lines = [f'# Generated by model/gen/gen_register_file_tc.py '
                 f'(data_seed={seed}, vectors={args.vectors})\n']
        lines += gen_one(rng, args.vectors)
        (out / 'stim.txt').write_text(''.join(lines))
        (out / 'meta.json').write_text(json.dumps(dict(
            data_seed=seed,
            vectors=args.vectors,
            format_version=1,
            module='gemm_register_file',
            generator='model/gen/gen_register_file_tc.py',
        ), indent=2) + '\n')
        print(out)


if __name__ == '__main__':
    main()
