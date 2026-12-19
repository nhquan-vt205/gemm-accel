"""Mô hình tham chiếu của gemm_local_sram: ánh xạ địa chỉ logic → (sub-bank, địa chỉ cục bộ).

Kiểm tra cho P = 4, 8 và NB = 1, 2:
  * ánh xạ là song ánh (mỗi word logic có đúng một ô vật lý);
  * mỗi truy cập song song của array / VPU chạm P (hoặc P/4) sub-bank khác nhau;
  * DMA ghi A, B, BIAS theo bố cục logic rồi array / VPU đọc ra đúng phần tử;
  * VPU ghi C (INT32 và INT8) rồi DMA đọc theo bố cục logic ra đúng giá trị.
Chạy:  python3 gemm_sram_model.py
"""
import random


def lg(x):
    return x.bit_length() - 1


def map_a(a, P):            # a = {i[4:0], kw[2:0]}
    i, kw = a >> 3, a & 7
    return i % P, ((i >> lg(P)) << 3) | kw


def map_b(a, P):            # a = {k[4:0], jw[2:0]}
    Q = P // 4
    k, jw = a >> 3, a & 7
    return jw % Q, (k << (3 - lg(Q))) | (jw >> lg(Q))


def map_bias(a, P):         # a = j[4:0]
    return a % P, a >> lg(P)


def map_c(a, P):            # a[9:0], INT32 {i, j} hoặc INT8 {i, jw}
    return a % P, a >> lg(P)


DEPTH = lambda P: dict(A=256 // P, B=256 // (P // 4), BIAS=32 // P, C=1024 // P)
NSUB = lambda P: dict(A=P, B=P // 4, BIAS=P, C=P)
MAPS = dict(A=map_a, B=map_b, BIAS=map_bias, C=map_c)
SIZE = dict(A=256, B=256, BIAS=32, C=1024)


class Sram:
    def __init__(self, P, NB):
        self.P, self.NB = P, NB
        self.m = {(buf, b, s): [None] * DEPTH(P)[buf]
                  for buf in MAPS for b in range(NB) for s in range(NSUB(P)[buf])}

    # ---- phía DMA
    def dma_write(self, buf, bank, a, data):
        s, l = MAPS[buf](a, self.P)
        self.m[(buf, bank, s)][l] = data

    def dma_read_c(self, bank, a):
        s, l = map_c(a, self.P)
        return self.m[('C', bank, s)][l]

    # ---- phía array / VPU (trả về danh sách sub-bank chạm tới để kiểm xung đột)
    def a_read(self, bank, i0, k):
        P = self.P
        subs, out = [], []
        for r in range(P):
            s, l = r, ((i0 >> lg(P)) << 3) | (k >> 2)
            subs.append(s)
            w = self.m[('A', bank, s)][l]
            out.append(None if w is None else (w >> (8 * (k & 3))) & 0xFF)
        return out, subs

    def b_read(self, bank, k, j0):
        P = self.P; Q = P // 4
        subs, out = [], []
        for s in range(Q):
            l = (k << (3 - lg(Q))) | ((j0 >> 2) >> lg(Q))
            subs.append(s)
            w = self.m[('B', bank, s)][l]
            for e in range(4):
                out.append(None if w is None else (w >> (8 * e)) & 0xFF)
        return out, subs

    def bias_read(self, bank, j0):
        P = self.P
        return [self.m[('BIAS', bank, c)][j0 >> lg(P)] for c in range(P)], list(range(P))

    def c_write(self, bank, fmt, i, j0, data, mask):
        P = self.P; Q = P // 4
        subs = []
        if fmt == 0:
            for c in range(P):
                if not mask[c]: continue
                a = (i << 5) | (j0 + c)
                s, l = map_c(a, P)
                assert s == c
                subs.append(s)
                self.m[('C', bank, s)][l] = data[c]
        else:
            base = j0 >> 2
            for s in range(P):
                w = (s - base) % P            # word thứ w của đoạn hàng rơi vào sub-bank s
                if w >= Q: continue
                a = (i << 3) | (base + w)
                s2, l = map_c(a, P)
                assert s2 == s
                old = self.m[('C', bank, s)][l] or 0
                for e in range(4):
                    c = 4 * w + e
                    if mask[c]:
                        old = (old & ~(0xFF << 8 * e)) | ((data[c] & 0xFF) << 8 * e)
                subs.append(s)
                self.m[('C', bank, s)][l] = old
        return subs


# =============================================================================
# Cycle model of the gemm_local_sram ports (P = 8, NB = 2), spec sec 5 - 8.
# Used by model/gen/gen_local_sram_tc.py to build the expected output stream.
#
# A port command for one cycle is a dict with the keys of CMD_KEYS (all ints;
# c_data is the 256-bit bus). step(cmd) returns the outputs visible in that cycle
# (registered by earlier cycles), then applies the clock edge that ends it.
# Unknown bytes (never written, RAM output never loaded) are None.
# =============================================================================
CMD_KEYS = ('rst', 'clr',
            'dw_v', 'dw_buf', 'dw_bank', 'dw_addr', 'dw_data',
            'dr_v', 'dr_bank', 'dr_addr',
            'cb_a', 'cb_b', 'cb_bias', 'cb_c', 'act',
            'a_en', 'a_row', 'a_k',
            'b_en', 'b_k', 'b_col',
            'bias_en', 'bias_col',
            'c_en', 'c_fmt', 'c_row', 'c_col', 'c_mask', 'c_data',
            'xc')

PHYS = dict(A=(8, 32), B=(2, 128), BIAS=(8, 4), C=(8, 128))   # (sub-banks, depth) per bank
DW_BUF = ('A', 'B', 'BIAS')


def idle_cmd(**kw):
    c = dict.fromkeys(CMD_KEYS, 0)
    c.update(kw)
    return c


def word_bytes(w):
    return [(w >> (8 * e)) & 0xFF for e in range(4)]


def bytes_word(bs):
    """Word value, or None if a byte is unknown."""
    if any(b is None for b in bs):
        return None
    return sum(b << (8 * e) for e, b in enumerate(bs))


def c_touch(c):
    """C sub-banks written by the row write of cmd c: {s: (local addr, bytes or None per byte)}."""
    out = {}
    if not c['c_en']:
        return out
    for s in range(8):
        if c['c_fmt'] == 0:
            be = [(c['c_mask'] >> s) & 1] * 4
            addr = (c['c_row'] << 2) | (c['c_col'] >> 3)
            word = (c['c_data'] >> (32 * s)) & 0xFFFFFFFF
        else:
            w = s & 1
            hit = (s >> 1) == (c['c_col'] >> 3)
            be = [((c['c_mask'] >> (4 * w + e)) & 1) if hit else 0 for e in range(4)]
            addr = c['c_row']
            word = (c['c_data'] >> (32 * w)) & 0xFFFFFFFF
        if any(be):
            wb = word_bytes(word)
            out[s] = (addr, [wb[e] if be[e] else None for e in range(4)])
    return out


def as02_conflict(c):
    """(sub-bank conflict, bank-level conflict) of spec AS-02, before the i_comp_active gate."""
    dw = c['dw_v'] and c['dw_buf'] in (0, 1, 2)
    buf = DW_BUF[c['dw_buf']] if dw else None
    sub = ((buf == 'A' and c['a_en'] and c['dw_bank'] == c['cb_a']) or
           (buf == 'B' and c['b_en'] and c['dw_bank'] == c['cb_b']) or
           (buf == 'BIAS' and c['bias_en'] and c['dw_bank'] == c['cb_bias']) or
           (c['dr_v'] and c['dr_bank'] == c['cb_c'] and (c['dr_addr'] & 7) in c_touch(c)))
    bank = ((buf == 'A' and c['dw_bank'] == c['cb_a']) or
            (buf == 'B' and c['dw_bank'] == c['cb_b']) or
            (buf == 'BIAS' and c['bias_en'] and c['dw_bank'] == c['cb_bias']) or
            (c['dr_v'] and c['dr_bank'] == c['cb_c']))
    return bool(sub), bool(bank)


class SramCycle:
    def __init__(self):
        self.mem = {(x, b, s): [[None] * 4 for _ in range(d)]
                    for x, (n, d) in PHYS.items() for b in range(2) for s in range(n)}
        self.rq = {key: [None] * 4 for key in self.mem}     # RAM output registers
        self.rvalid = 0
        # outputs of the next cycle: lane lists (None = no read last cycle)
        self.nxt = dict(a=None, b=None, bias=None, dr=None)

    def step(self, c):
        out = dict(self.nxt)
        out['rvalid'] = 0 if c['rst'] else self.rvalid        # asynchronous reset
        if not out['rvalid']:
            out['dr'] = None
        # ---- per sub-bank requests: key -> (we, local addr, bytes or None per byte)
        dma, cmp = {}, {}
        if c['dw_v'] and c['dw_buf'] in (0, 1, 2):
            buf, a = DW_BUF[c['dw_buf']], c['dw_addr']
            s, l = MAPS[buf](a, 8)
            dma[(buf, c['dw_bank'], s)] = (1, l, word_bytes(c['dw_data']))
        if c['dr_v']:
            a = c['dr_addr']
            dma[('C', c['dr_bank'], a & 7)] = (0, a >> 3, None)
        if c['a_en']:
            for r in range(8):
                cmp[('A', c['cb_a'], r)] = (0, ((c['a_row'] >> 3) << 3) | (c['a_k'] >> 2), None)
        if c['b_en']:
            for s in range(2):
                cmp[('B', c['cb_b'], s)] = (0, (c['b_k'] << 2) | (c['b_col'] >> 3), None)
        if c['bias_en']:
            for s in range(8):
                cmp[('BIAS', c['cb_bias'], s)] = (0, c['bias_col'] >> 3, None)
        for s, (l, wb) in c_touch(c).items():
            cmp[('C', c['cb_c'], s)] = (1, l, wb)
        lost = set(dma) & set(cmp)                         # D-12: DMA wins
        ops = dict(cmp)
        ops.update(dma)
        # ---- clock edge: RAM writes / reads
        for key, (we, l, wb) in ops.items():
            if we:
                for e in range(4):
                    if wb[e] is not None:
                        self.mem[key][l][e] = wb[e]
            else:
                self.rq[key] = list(self.mem[key][l])
        # ---- output lanes of the next cycle (a lost compute read is unknown)
        def rd(key, e=None):
            if key in lost:
                return None
            return self.rq[key][e] if e is not None else bytes_word(self.rq[key])
        k = c['a_k']
        self.nxt = dict(
            a=[rd(('A', c['cb_a'], r), k & 3) for r in range(8)] if c['a_en'] else None,
            b=[rd(('B', c['cb_b'], j // 4), j % 4) for j in range(8)] if c['b_en'] else None,
            bias=[rd(('BIAS', c['cb_bias'], j)) for j in range(8)] if c['bias_en'] else None,
            dr=list(self.rq[('C', c['dr_bank'], c['dr_addr'] & 7)]) if c['dr_v'] else None)
        self.rvalid = 0 if (c['rst'] or c['clr']) else c['dr_v']
        return out


if __name__ == '__main__':
    rng = random.Random(5)
    n = 0
    for P in (4, 8):
        for buf, f in MAPS.items():
            cells = {f(a, P) for a in range(SIZE[buf])}
            assert len(cells) == SIZE[buf]
            assert all(0 <= s < NSUB(P)[buf] and 0 <= l < DEPTH(P)[buf] for s, l in cells)
        for NB in (1, 2):
            for trial in range(60):
                M = rng.randint(1, 32); N = rng.randint(1, 8) * 4; K = rng.randint(1, 8) * 4
                sr = Sram(P, NB)
                bank = rng.randrange(NB)
                A = [[rng.randint(0, 255) for _ in range(K)] for _ in range(M)]
                B = [[rng.randint(0, 255) for _ in range(N)] for _ in range(K)]
                bias = [rng.randint(0, 2**32 - 1) for _ in range(N)]
                for i in range(M):                     # DMA LOAD_A: word {i, kw}
                    for kw in range(K // 4):
                        sr.dma_write('A', bank, (i << 3) | kw, sum(A[i][4 * kw + e] << 8 * e for e in range(4)))
                for k in range(K):
                    for jw in range(N // 4):
                        sr.dma_write('B', bank, (k << 3) | jw, sum(B[k][4 * jw + e] << 8 * e for e in range(4)))
                for j in range(N):
                    sr.dma_write('BIAS', bank, j, bias[j])
                for i0 in range(0, M, P):
                    for k in range(K):
                        v, subs = sr.a_read(bank, i0, k)
                        assert len(set(subs)) == len(subs)
                        for r in range(P):
                            if i0 + r < M: assert v[r] == A[i0 + r][k]
                for k in range(K):
                    for j0 in range(0, N, P):
                        v, subs = sr.b_read(bank, k, j0)
                        assert len(set(subs)) == len(subs)
                        for c in range(P):
                            if j0 + c < N: assert v[c] == B[k][j0 + c]
                for j0 in range(0, N, P):
                    v, _ = sr.bias_read(bank, j0)
                    for c in range(P):
                        if j0 + c < N: assert v[c] == bias[j0 + c]
                for fmt in (0, 1):
                    Cm = [[rng.randint(0, 2**32 - 1) if fmt == 0 else rng.randint(0, 255)
                           for _ in range(N)] for _ in range(M)]
                    for i in range(M):
                        for j0 in range(0, N, P):
                            mask = [1 if j0 + c < N else 0 for c in range(P)]
                            subs = sr.c_write(bank, fmt, i, j0, [Cm[i][j0 + c] if mask[c] else 0 for c in range(P)], mask)
                            assert len(set(subs)) == len(subs)
                    for i in range(M):
                        if fmt == 0:
                            for j in range(N): assert sr.dma_read_c(bank, (i << 5) | j) == Cm[i][j]
                        else:
                            for jw in range(N // 4):
                                w = sr.dma_read_c(bank, (i << 3) | jw)
                                assert w == sum(Cm[i][4 * jw + e] << 8 * e for e in range(4))
                n += 1
    print("SRAM: song ánh và không xung đột sub-bank; %d cấu hình nạp/đọc/ghi khớp" % n)
