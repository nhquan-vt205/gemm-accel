# Systolic array vplan

DUT is `gemm_systolic_array` (P = 8, `L_VPU = gemm_pkg::VPU_LATENCY` = 4) with its submodules `gemm_tile_seq`, `gemm_skew`, `gemm_pe_grid` (`gemm_pe`) and `gemm_drain`.
Spec: `docs/modules/systolic_array/gemm_systolic_array_spec.pdf`, cited below as "sec" / "par" / "table".

Every check is exact to the cycle. Cycle 0 is the cycle with `i_pe_start` = 1 (spec table 6-1).

## 1. Environment

| Item | File |
|---|---|
| TB top | `src/tb/unit/systolic_array/tb_gemm_systolic_array.sv` (+ `.f`) |
| Data TC runner | `src/tb/unit/systolic_array/default_tc/tc.sv` |
| SVA checker | `src/tb/unit/systolic_array/sva/` |
| Directed TCs | `src/tc/unit/systolic_array/TC_SA_0xx/tc.sv` (hand-written) + generated data |
| Random TCs | `src/tc/unit/systolic_array/random_s<seed>/` (generated data only) |
| Generator | `model/gen/gen_systolic_array_tc.py` |
| Expected values | `model/gemm_systolic_array_model.py` (cycle model, row trace), cross-checked against `model/gemm_golden.py` |
| Pattern lists | `src/sim/regress/systolic_array/pat.list` (directed), `random.list` (random) |

### TB file structure

The TB follows the VPU and DMA layout. Paths are relative to `src/tb/unit/systolic_array/`.

| File | Content |
|---|---|
| `tb_gemm_systolic_array.sv` | Top: signals, DUT, SVA checker instance, includes, main sequence (reset → `run_tc()` → summary), watchdog (`+WDOG_NS`), waves |
| `tb_gemm_systolic_array.f` | File list: pkg, RTL, `sva/sa_sva_checker.sv`, TB top |
| `env/sa_tb_types.svh` | Run state (`checks`, `errors`, `cyc`, `proto_chk_en`), `log_check` / `log_info` / `check_eq_int`, structs `sa_seg_t`, `sa_job_t` |
| `env/sa_tb_data.svh` | TC data: `jobs[]`, A/B memories, expected row queue, `load_jobs()`, `load_job(j)` |
| `bfm/sa_tb_sram_bfm.svh` | A/B SRAM model, 1-cycle latency |
| `api/sa_tb_driver.svh` | Stimulus API for `tc.sv`: `step_idle`, `apply_reset`, `start_job`, `soft_clear_at`, `reset_at`, `spurious_start_at` |
| `api/sa_tb_scoreboard.svh` | CHK-RD/ROW/DONE/BUSY/CLR/JOB monitor, `wait_done`, `run_job`, `run_all_jobs` |
| `sva/sa_sva_checker.sv` | Module bound to the DUT ports. It includes the two files below |
| `sva/sa_sva_trackers.svh` | `sva_errors`, `sva_fail()`, reference state (`busy_m`, `done_cnt`, `final_hist`, `clr_hist`), cover counters, `print_cov_summary()` |
| `sva/sa_sva_rules.svh` | AS-02, AS-05 … AS-09, BB-01 … BB-06, cover properties |

The SRAM model has 1-cycle latency. For a lane outside the matrix (row ≥ M, column ≥ N), or a cycle without a read request, it drives `X`. On Questa this exposes any use of lanes that the RTL should ignore.

### Testcase data (format_version 1)

| File | Content |
|---|---|
| `jobs.txt` | `j M N K done_cycle n_rows gap clr_cycle` per job. `gap` and `clr_cycle` are used only by `default_tc` |
| `job<j>_a.hex`, `job<j>_b.hex` | 32 words × 256 bit for `$readmemh` (word i, byte k = A[i][k]; word k, byte j = B[k][j]) |
| `job<j>_exp.txt` | `cycle i j0 mask data`, one row segment per line, from the model trace |
| `meta.json` | data seeds, generator, job list |

## 2. Checkers

All checkers run in every TC. A scoreboard failure prints a `FAIL` line and counts in `errors`. An SVA checker failure calls `sva_fail()`, which counts in `sva_errors`. The TB adds `sva_errors` to `errors` before the verdict, so an SVA failure fails the test on every simulator.

### Scoreboard (`api/sa_tb_scoreboard.svh`, `api/sa_tb_driver.svh`)

| ID | Check | Spec |
|---|---|---|
| CHK-RD | Reads happen only at `S_n + k` (`S_n = 1 + n·I`, k < K), with `o_a_rd_row = i0`, `o_b_rd_col = j0`, `o_a_rd_k = o_b_rd_k = k`, and no read outside the task | par 3-2, par 6-3 |
| CHK-BUSY | `o_busy` = 1 exactly in cycles 1 … done; otherwise 0 | par 3-2, sec 5.6 |
| CHK-ROW | Each `o_row_valid` matches the next expected segment: cycle `D_n(r)`, `o_row_idx`, `o_row_col`, `o_row_mask`, and data on mask lanes. A segment that is not expected is an error | table 6-1, par 3-2 |
| CHK-DONE | `o_pe_done` comes in the predicted cycle (D-06), after all rows | table 6-1/6-2 |
| CHK-CLR | After `i_soft_clr` or `rst_n`: no row, read or `o_pe_done` of the aborted task, and `o_busy` = 0 from the next cycle | par 7-1 |
| CHK-RST | During `rst_n` = 0, the outputs `o_busy`, `o_pe_done`, `o_row_valid` and `o_*_rd_en` are 0 (asynchronous) | par 7-1 |
| CHK-JOB | At the end of a job: done count = 1 and rows seen = M·T_N | par 3-2 |

### SVA checker (`sva/`)

The rules are disabled during reset and while `proto_chk_en` = 0 (around `apply_reset`).

| ID | Rule | Spec |
|---|---|---|
| AS-02 | `o_a_rd_en == o_b_rd_en` | par 8-2 |
| AS-05 | `i_matrix_dim` stable while `o_busy` | par 8-2 |
| AS-06 | `o_row_idx < M`, `o_row_col < N` | par 8-2 |
| AS-07 | `o_pe_done` only while busy, once per accepted start | par 8-2 |
| AS-08 | `o_pe_done(t)` = drain final flag `(t − L_VPU − 1)` when there is no clear in that window | sec 5.6 |
| AS-09 | `i_matrix_dim[31:24]` = 0 | par 8-2 |
| BB-01 | On a read: `o_a_rd_k == o_b_rd_k`, row and column multiples of 8, all inside M/N/K | par 3-2 |
| BB-02 | On a row: `o_row_col` multiple of 8, `o_row_mask[c] = (o_row_col + c < N)` | sec 4 |
| BB-03 | Reads, rows and done only while `o_busy` | par 3-2 |
| BB-04 | The cycle after `i_soft_clr`: no busy, read, row or done | par 7-1 |
| BB-05 | `o_busy` equals the reference model (start, done, clear) | sec 5.6 |
| BB-06 | No X on control outputs; no X on row fields while `o_row_valid` or on read addresses while `o_a_rd_en` | — |

At the end of a test, `print_cov_summary()` prints a `[COV]` line with hit counts. It counts accepted, back-to-back, spurious and start+clear starts, K < 8 and K ≥ 8, partial M and N, full and partial rows, dones, clear phase (idle, issue, drain, done line, done cycle) and reset while busy.

The RTL assertions AS-01 … AS-06 and AS-09 also run in every simulation. They print in the log, but only the TB checker counts toward PASS/FAIL.

## 3. Testcases

| TC ID | Checklist | Pass condition | Spec |
|---|---|---|---|
| TC_SA_001 | Basic task (8, 8, 4) | Reads at cycles 1 … 4, rows at 15 … 22, `o_pe_done` at 27, `o_busy` in cycles 1 … 27; data = golden | fig 6-1, 6-2 |
| TC_SA_002 | Cycle counts of table 6-2: (32,32,32), (20,12,8), (8,8,4), (2,4,4), (1,4,4) | `o_pe_done` at 535, 67, 27, 21, 20; every row and read checked | table 6-2, D-06 |
| TC_SA_003 | M, N not multiple of 8: M ∈ {1, 7, 9, 15, 17, 25, 31, 32}, N ∈ {4, 12, 20, 28} | No row for i ≥ M; `o_row_mask[c] = (j0 + c < N)`; all (i, j0) exactly once | sec 4 (D-26) |
| TC_SA_004 | K range: 4 (I = 8, bubble slots), 8, 12, 16, 28, 32 (I = K) | Read schedule `S_n + k`, no read in bubble slots; tile spacing I = max(K, 8) | sec 4, table 6-1 |
| TC_SA_005 | INT8 extremes, K = 32: all −128, all 127, −128 × 127, checkerboard | Signed products and INT32 sums equal golden | sec 4 (MAC), par 8-1 |
| TC_SA_006 | Back-to-back tasks: each `i_pe_start` in the cycle right after `o_pe_done` | Each task is exact; no row or done from one task mixes into the next | par 3-2 |
| TC_SA_007 | `i_pe_start` while busy: cycle 1, during ISSUE, during drain, and in the `o_pe_done` cycle | Ignored: schedule, rows and done of the running task are unchanged; AS-01 reports each one (4 expected) | par 3-2, AS-01 |
| TC_SA_008 | `i_soft_clr` at cycle 3 (ISSUE), 20 (ISSUE + first drain), 45 (last-tile drain), 51 (done delay line), 55 (done cycle) of a (16,16,8) task | CHK-CLR. `o_pe_done` count = 0, except 1 for the clear in the done cycle (done is already registered). The next task runs normally | par 7-1 |
| TC_SA_009 | Asynchronous `rst_n` during ISSUE (cycle 20) and during drain (cycle 47) | CHK-RST, CHK-CLR; the next task runs normally | par 7-1 |
| TC_SA_010 | `i_pe_start` and `i_soft_clr` in the same cycle | Clear wins: no read, row or done, `o_busy` stays 0; the next task runs normally | par 7-1 |
| TC_SA_011 | Idle after reset; `i_matrix_dim` changes without a start | No activity; the next task runs normally | par 3-2 |
| random_s101 … s103 | 10 random tasks each: M ∈ 1 … 32, N, K ∈ {4 … 32} step 4, gaps 0 … 7, about 15 % with `i_soft_clr` at a random cycle | All checkers | — |

### Requirement coverage

| Requirement | TCs |
|---|---|
| GEMM values, signed INT8/INT32 | all; corner values TC_SA_005 |
| Tile order (tj inner, ti outer), read schedule | all (CHK-RD) |
| Partial tiles (rows, mask) | TC_SA_003, random |
| K < 8 bubbles, K ≥ 8 | TC_SA_004, random |
| Exact timing, D-06 | TC_SA_001, TC_SA_002, all (CHK-ROW, CHK-DONE) |
| `o_busy` / start handshake | TC_SA_006, TC_SA_007, TC_SA_011 |
| Soft clear, reset | TC_SA_008, TC_SA_009, TC_SA_010, random |
| AS-01 | TC_SA_007 (expected fire) |
| AS-02 … AS-09 | TB SVA checker (counted) and RTL SVA, all TCs (must not fire) |
| Interface rules BB-01 … BB-06 | TB SVA checker, all TCs |
| Elaboration checks (P ≠ 8, `L_VPU` ≠ `VPU_LATENCY`) | lint with `-GL_VPU=3` (not a simulation TC) |
| All outputs registered | review of RTL (not a simulation TC) |

## 4. Running

```sh
# data for directed TCs (tc.sv is kept) and new random TCs
python3 model/gen/gen_systolic_array_tc.py --preset all --force
make gen-tc GEN=model/gen/gen_systolic_array_tc.py GEN_ARGS="--seed 201 --count 2 --jobs 10"

# one TC; +VERBOSE=0 prints only FAIL lines
make sim SIM=verilator TB=tb_gemm_systolic_array TC=unit/systolic_array/TC_SA_002
make sim TB=tb_gemm_systolic_array TC=unit/systolic_array/random_s101 PLUSARGS="+VERBOSE=0"

# regression
make regress LIST=systolic_array/pat SIM=verilator
make regress PATLIST=src/sim/regress/systolic_array/random.list SIM=questa
```

## 5. Notes and limits

- **TC_SA_007 on Verilator.** It needs `PLUSARGS=+verilator+error+limit+100` (set in `pat.list`), because Verilator stops at the first assertion error. Questa reports the error and continues.
- **RTL assertions are not counted.** The assertions inside the RTL (AS-01 … AS-06, AS-09) only print. The TB checker repeats AS-02 and AS-05 … AS-09 and counts them. AS-01 (start while busy) is expected in TC_SA_007, so it is not repeated. AS-03 and AS-04 (drain internals) are checked only through their effect on rows and done.
- **Coverage is counters, not covergroups.** The `[COV]` line and the cover properties report hits. There is no merged coverage database.
- **Fixed P.** P = 8 is the only supported value (D-04).
