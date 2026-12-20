#!/usr/bin/env python3
"""Collect the [PERF] lines of a top-level regression run into one table.

Reads only what the testbench already printed (no re-simulation):
  python3 src/sim/scripts/collect_top_perf.py src/sim/out/regress/<run_id> [--md]

Columns per task: descriptor chain, MAC count, the four PERF counters read over
MMIO, cycles the array was busy, overlap cycles and AXI traffic. Derived numbers:
  macs/cycle  = MAC / PERF_TOTAL                       (peak = P*P = 64)
  util        = macs/cycle / 64
  dram_words  = rd_beats + wr_beats                    (4 byte each)
  bytes/cycle = 4 * dram_words / PERF_TOTAL
"""
import argparse
import json
from pathlib import Path
import re
import statistics
import sys

PERF = re.compile(r'^\[PERF\] (.*)$', re.M)
PEAK_MACS = 64          # P * P của baseline (D-04)


def parse_log(path):
    rows = []
    text = Path(path).read_text(errors='replace')
    for body in PERF.findall(text):
        row = {}
        for field in body.split():
            key, _, value = field.partition('=')
            row[key] = int(value, 16 if key == 'ptr' else 10)
        rows.append(row)
    return rows


def load_run(run):
    run = Path(run)
    data = json.loads((run / 'results.json').read_text())
    out = []
    for r in data['results']:
        name = Path(r['tc']).name
        params = ' '.join(v for v in r.get('extra', []) if v.startswith('PARAMS='))
        params = params.replace('PARAMS=', '').strip() or 'baseline'
        for row in parse_log(r['log']):
            out.append(dict(tc=name, seed=r['seed'], params=params,
                            status=r['status'], **row))
    return data, out


def table(rows, markdown):
    head = ['TC', 'cfg', 'seed', 'jobs', 'MAC', 'code', 'total', 'load', 'comp',
            'store', 'pe', 'ovl2', 'ovl3', 'rd_w', 'wr_w', 'MAC/cyc', 'util%',
            'B/cyc']
    body = []
    for r in rows:
        total = r['total']
        body.append([r['tc'], r['params'], str(r['seed']), str(r['jobs']),
                     str(r['macs']), str(r['code']), str(total), str(r['load']),
                     str(r['comp']), str(r['store']), str(r['pe']), str(r['ovl2']),
                     str(r['ovl3']), str(r['rd_beats']), str(r['wr_beats']),
                     f"{r['macs']/total:.1f}", f"{100*r['macs']/total/PEAK_MACS:.1f}",
                     f"{4*(r['rd_beats']+r['wr_beats'])/total:.2f}"])
    width = [max(len(x) for x in col) for col in zip(head, *body)] if body else []
    lines = []
    if markdown:
        lines.append('| ' + ' | '.join(head) + ' |')
        lines.append('|' + '|'.join('---' for _ in head) + '|')
        lines.extend('| ' + ' | '.join(row) + ' |' for row in body)
    else:
        lines.append('  '.join(h.ljust(w) for h, w in zip(head, width)))
        lines.extend('  '.join(c.ljust(w) for c, w in zip(row, width)) for row in body)
    return '\n'.join(lines)


def summary(rows):
    done = [r for r in rows if r['code'] == 0]
    if not done:
        return 'no completed task in this run'
    mpc = [r['macs'] / r['total'] for r in done]
    load = [100 * r['load'] / r['total'] for r in done]
    comp = [100 * r['comp'] / r['total'] for r in done]
    store = [100 * r['store'] / r['total'] for r in done]
    ovl = [100 * (r['ovl2'] + r['ovl3']) / r['total'] for r in done]
    big = max(done, key=lambda r: r['macs'])
    return '\n'.join([
        f'tasks: {len(rows)} ({len(done)} DONE, {len(rows)-len(done)} ERROR)',
        f'MAC/cycle: min {min(mpc):.1f}  median {statistics.median(mpc):.1f}  max {max(mpc):.1f}'
        f'  (peak {PEAK_MACS})',
        f'util: min {100*min(mpc)/PEAK_MACS:.1f}%  median {100*statistics.median(mpc)/PEAK_MACS:.1f}%'
        f'  max {100*max(mpc)/PEAK_MACS:.1f}%',
        f'phase share of PERF_TOTAL: load {statistics.median(load):.0f}%  '
        f'compute {statistics.median(comp):.0f}%  store {statistics.median(store):.0f}% (median)',
        f'cycles with two or three phases active: median {statistics.median(ovl):.0f}% of PERF_TOTAL',
        f'largest task: {big["tc"]} cfg={big["params"]} jobs={big["jobs"]} '
        f'MAC={big["macs"]} total={big["total"]} → {big["macs"]/big["total"]:.1f} MAC/cycle',
    ])


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('run', type=Path, help='regression run directory')
    ap.add_argument('--md', action='store_true', help='markdown table')
    ap.add_argument('--seed', type=int, help='keep one seed only')
    args = ap.parse_args()
    try:
        data, rows = load_run(args.run)
    except (OSError, ValueError, KeyError) as e:
        ap.error(str(e))
    if args.seed is not None:
        rows = [r for r in rows if r['seed'] == str(args.seed)]
    if not rows:
        print('no [PERF] line found', file=sys.stderr)
        return 1
    print(f"run: {args.run}  sim: {data['sim']}  list: {Path(data['list']).name}")
    print(table(rows, args.md))
    print()
    print(summary(rows))
    return int(any(r['status'] != 'PASS' for r in data['results']))


if __name__ == '__main__':
    raise SystemExit(main())
