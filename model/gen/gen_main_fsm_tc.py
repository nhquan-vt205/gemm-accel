#!/usr/bin/env python3
"""Generate Main FSM descriptor streams. See docs/verification/main_fsm_vplan.md."""
import argparse
import itertools
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'model'))
from gemm_sched_model import Dram, make_chain


def encode(job):
    j = job
    flags = sum(j[key] << bit for bit, key in enumerate(('LAST', 'WAITP', 'REUSE', 'POST', 'RELU')))
    return [j['M'] | j['N'] << 8 | j['K'] << 16, j['A'], j['B'], j['C'],
            j['LDA'] | j['LDB'] << 16, j['LDC'], flags, j['NEXT'], j['BIAS'],
            j['QM0'] & 0xffffffff, j['QSH'], 0xcafe1234, 0, 0, 0, 0]


def stream(descs, *, count=None, code=0, rd=-1, wr=-1, soft=0, hold=0, ptr=None):
    """One task. rd encodes 4 * job index + DMA destination."""
    if count is None:
        count = len(descs)
    if ptr is None:
        ptr = descs[0][0]
    header = f'{len(descs)} {count} {code} {rd} {wr} {soft} {hold} {ptr:08x}'
    lines = [' '.join(f'{v:08x}' for v in [addr, *words]) for addr, words in descs]
    return '\n'.join([header, *lines]) + '\n'


def chain(n=1, dim=0x080808, post=False, reuse=False):
    descs = []
    for i in range(n):
        addr = 0x80001000 + i * 0x80
        base = 0x81000000 + i * 0x10000
        flags = (i == n - 1) | (post << 3) | ((i > 0 and reuse) << 2)
        words = [dim, base, base + 0x2000, base + 0x4000, 0, 0, flags, addr + 0x80,
                 base + 0x6000, 0x60000000 + i, i, 0xdeadbeef, 0, 0, 0, 0]
        descs.append((addr, words))
    return descs


def directed():
    good = stream(chain())
    yield 'TC_FSM_001', good + stream(chain(dim=0x202020)) + stream(chain(dim=0x040401))
    jobs = chain(4, post=True, reuse=True)
    jobs[0][1][4:7] = [0x0010000c, 16, 24]
    jobs[1][1][2] = 3  # B ignored under REUSE_B
    jobs[1][1][10] = 31
    jobs[1][1][9] = 0x80000001
    jobs[2][1][6] = 4  # skip BIAS, retain B
    jobs[2][1][8] = 1
    jobs[3][1][7] = 1  # NEXT ignored under LAST
    yield 'TC_FSM_002', stream(jobs, hold=120)
    jobs = chain(3, post=True)
    jobs[1][1][1] = jobs[0][1][3]
    jobs[1][1][6] |= 2
    yield 'TC_FSM_003', stream(jobs, hold=80)
    yield 'TC_FSM_004', ''.join(stream(chain(), ptr=0x80001000 + (1 << b), count=0, code=1)
                                for b in range(6)) + good
    bad = [(0, v) for v in (0x080800, 0x080821, 0x080841, 0x080008, 0x080608, 0x082408,
                            0x000808, 0x060808, 0x240808, 0x01080808)]
    bad += [(1, 1), (2, 2), (3, 3), (4, 4), (4, 9), (4, 4 << 16), (4, 10 << 16),
            (5, 28), (5, 33), (5, 65536), (6, 17), (6, 5), (6, 33), (10, 32)]
    bad += [(w, 1 << 31) for w in range(12, 16)]
    checks = []
    for word, value in bad:
        descs = chain()
        descs[0][1][word] = value
        checks.append(stream(descs, code=1, count=0))
    for word, value in [(8, 1), (7, 4), (5, 4), (6, 12), (4, 4 << 16)]:
        descs = chain(3, post=True)
        descs[1][1][word] = value
        if word == 6:
            descs[1][1][0] = 0x080c08
        if word == 4:
            descs[1][1][6] |= 4
        checks.append(stream(descs, code=1, count=1))
    yield 'TC_FSM_005', ''.join(checks) + good
    yield 'TC_FSM_006', ''.join(stream(chain(4, post=True), rd=8 + dst, count=2,
                                        code=4 if dst == 3 else 2) for dst in range(4)) + good
    yield 'TC_FSM_007', stream(chain(5), wr=0, hold=260, code=3, count=0) + good
    # A later store response supersedes a previously observed FETCH fault.
    yield 'TC_FSM_008', stream(chain(4), wr=0, rd=11, hold=200, code=3, count=0) + good
    yield 'TC_FSM_009', ''.join(stream(chain(4), soft=i, hold=140) + good for i in range(1, 8))
    yield 'TC_FSM_010', stream(chain(7, dim=0x202020, reuse=True), hold=690) + good

    # Force simultaneous errors, then block COMPUTE(1) at its grant edge.
    yield 'TC_FSM_011', (stream(chain(4), wr=0, rd=11, hold=-1, code=3, count=0)
                         + stream(chain(3), wr=0, hold=-2, code=3, count=0) + good)
    yield 'TC_FSM_012', (stream(chain(), soft=6, hold=15) + good
                         + stream(chain(3), soft=7, wr=0, hold=100) + good)
    # Reset through the register file, including commands with a full 16-beat burst.
    yield 'TC_FSM_013', ''.join(stream(chain(dim=0x202020), soft=i) + good
                                for i in range(1, 6))

    # Cross 4 KiB within a row, both with padding and with packed rows.
    boundary = []
    for post in (False, True):
        for padded in (False, True):
            descs = chain(dim=0x202020, post=post)
            w = descs[0][1]
            w[1:4] = [0x81000ffc, 0x82000ff4, 0x83000ff8]
            w[8] = 0x84000ffc
            if padded:
                w[4:6] = [0xfffc0024, 0xfffc]
            boundary.append(stream(descs))
    yield 'TC_FSM_014', ''.join(boundary)
    # R_RB of each REUSE_B job lands on PE done of the previous job on the same B bank.
    yield 'TC_FSM_015', stream(chain(3, dim=0x202020, reuse=True), hold=-3) + good


def descriptor_sweep():
    """All legal dimensions and output formats, then one invalid field at a time."""
    rows, aligned = range(1, 33), range(4, 33, 4)
    for m, n, k, post in itertools.product(rows, aligned, aligned, (True, False)):
        descs = chain(dim=m | n << 8 | k << 16, post=post)
        descs[0][1][9] = 0x80000000
        descs[0][1][10] = (k + m + n) % 32
        yield stream(descs)
    for offset, legal in [(0, rows), (8, aligned), (16, aligned)]:
        for value in range(256):
            if value not in legal:
                dim = (0x080808 & ~(255 << offset)) | (value << offset)
                yield stream(chain(dim=dim), count=0, code=1)
    reserved = [(0, 24), (5, 16), (6, 5), (10, 5)] + [(w, 0) for w in range(12, 16)]
    for word, low in reserved:
        for bit in range(low, 32):
            descs = chain()
            descs[0][1][word] |= 1 << bit
            yield stream(descs, count=0, code=1)


def random_cases(seed, count):
    rng = random.Random(seed)
    for i in range(count):
        dram = Dram()
        jobs = make_chain(rng, 1 + i % 7, dram)
        yield stream([(j['ADDR'], encode(j)) for j in jobs]), jobs, dram


def fault_cases(seed, count):
    """Rotate CFG, LOAD, STORE and FETCH faults at random job indices."""
    rng = random.Random(seed)
    for i, (_, jobs, _) in enumerate(random_cases(seed, count)):
        descs = [(job['ADDR'], encode(job)) for job in jobs]
        idx = rng.randrange(len(jobs))
        code = i % 4 + 1
        rd = wr = -1
        if code == 1:
            descs[idx][1][rng.randint(12, 15)] = 1 << rng.randrange(32)
        elif code == 2:
            destinations = [0]
            if not jobs[idx]['REUSE']:
                destinations.append(1)
            if jobs[idx]['POST']:
                destinations.append(2)
            rd = 4 * idx + rng.choice(destinations)
        elif code == 3:
            wr = idx
        else:
            rd = 4 * idx + 3
        yield stream(descs, count=idx, code=code, rd=rd, wr=wr, hold=rng.randrange(150))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--out', type=Path, default=ROOT / 'src/tc/unit/main_fsm')
    mode = p.add_mutually_exclusive_group()
    mode.add_argument('--seed', type=int)
    mode.add_argument('--sweep', action='store_true', help='check dimensions and reserved bits')
    p.add_argument('--count', type=int, default=14)
    p.add_argument('--faults', action='store_true', help='inject one error per chain')
    args = p.parse_args()
    if args.faults and args.seed is None:
        p.error('--faults requires --seed')
    cases = directed()
    if args.sweep:
        cases = [('sweep', ''.join(descriptor_sweep()))]
    elif args.seed is not None:
        if args.count < 1:
            p.error('count must be positive')
        if args.faults:
            cases = [(f'fault_s{args.seed}', ''.join(fault_cases(args.seed, args.count)))]
        else:
            cases = [(f'random_s{args.seed}', ''.join(s for s, _, _ in random_cases(args.seed, args.count)))]
    for name, contents in cases:
        folder = args.out / name
        folder.mkdir(exist_ok=False, parents=True)
        (folder / 'stim.txt').write_text(contents)


if __name__ == '__main__':
    main()
