# Local SRAM vplan

DUT is `gemm_local_sram` (P = 8, NB = 2) with its submodules `gemm_spm_a`, `gemm_spm_b`, `gemm_spm_bias`, `gemm_spm_c` and `gemm_spm_ram`.
Spec: `docs/modules/local_sram/gemm_local_sram_spec.pdf`, cited below as "sec" / "table" / "D-xx".

Every check is exact to the cycle. The TB plays one stimulus line per cycle and checks the outputs of that same cycle against one expected line. Stimulus cycle n = line n of `stim.txt` and `exp.txt`.

## 1. Environment

| Item | File |
|---|---|
| TB top | `src/tb/unit/local_sram/tb_gemm_local_sram.sv` (+ `.f`) |
| Data TC runner | `src/tb/unit/local_sram/default_tc/tc.sv` |
| SVA checker | `src/tb/unit/local_sram/sva/` |
| Directed TCs | `src/tc/unit/local_sram/TC_SPM_0xx/tc.sv` (hand-written) + generated data |
| Random TCs | `src/tc/unit/local_sram/random_s<seed>/` (generated data only) |
| Generator | `model/gen/gen_local_sram_tc.py` |
| Expected values | `model/gemm_sram_model.py` (`SramCycle`: ports, sub-banks, D-12 port mux, latency 1), cross-checked against a logical shadow in the generator |
| Pattern lists | `src/sim/regress/local_sram/pat.list` (directed), `random.list` (random) |

### TB file structure

The TB follows the systolic array, VPU and DMA layout. Paths are relative to `src/tb/unit/local_sram/`. There is no BFM: the DUT is the memory.

| File | Content |
|---|---|
| `tb_gemm_local_sram.sv` | Top: signals, DUT, SVA checker instance, includes, main sequence (reset → `run_tc()` → summary), watchdog (`+WDOG_NS`), waves |
| `tb_gemm_local_sram.f` | File list: RTL, `sva/spm_sva_checker.sv`, TB top |
| `env/spm_tb_types.svh` | Run state (`checks`, `errors`, `cyc`, `proto_chk_en`), `log_check` / `log_info` / `check_eq_int` / `expect_cov`, records `spm_cmd_t`, `spm_exp_t` |
| `env/spm_tb_data.svh` | `load_stim()`: reads `stim.txt` and `exp.txt` into `stim[$]`, `expq[$]` |
| `api/spm_tb_driver.svh` | `step_idle`, `drive_idle`, `apply_reset` (power-on), `drive_cmd`, `run_stim` |
| `api/spm_tb_scoreboard.svh` | CHK-RDY/RV/DR/A/B/BIAS against `exp.txt`, read counters |
| `sva/spm_sva_checker.sv` | Module bound to the DUT ports and the `xc` flag. It includes the two files below |
| `sva/spm_sva_trackers.svh` | `sva_errors`, `sva_fail()`, AS-02 terms (`conflict_sub`, `conflict_bank`), previous-cycle state, cover counters, `print_cov_summary()` |
| `sva/spm_sva_rules.svh` | AS-01 … AS-06, BB-01 … BB-03, cover properties |

### Expected values

`SramCycle.step(cmd)` returns the outputs visible in a cycle, then applies the clock edge. It models each sub-bank as a single-port RAM with an output register, the mux `en = dma_sel | cmp_sel` with DMA winning (D-12), the output select registers and the asynchronous reset of `o_dr_rvalid`. A byte is unknown (`None`) when it was never written, or when a compute read lost its sub-bank to the DMA. Unknown bytes and lanes are masked in `exp.txt` and not compared. A known lane that is `X` fails.

The generator also keeps a logical shadow (word layouts of spec table 4-1, no sub-bank mapping). Every known model output must equal the shadow value, until the first intended conflict cycle. The generator rejects stimulus that breaks AS-01, AS-03, AS-04, AS-06 or changes a compute bank while `i_comp_active` = 1, and checks that `xc` = 1 exactly in the cycles where AS-02 would fire.

### Testcase data (format_version 1)

| File | Content |
|---|---|
| `stim.txt` | One cycle per line, all fields hex: `rst clr dw_v dw_buf dw_bank dw_addr dw_data dr_v dr_bank dr_addr cb_a cb_b cb_bias cb_c act a_en a_row a_k b_en b_k b_col bias_en bias_col c_en c_fmt c_row c_col c_mask c_data xc`. `rst` = 1 pulls `rst_n` low in that cycle; `xc` = 1 marks an intended AS-02 conflict |
| `exp.txt` | One cycle per line, all fields hex: `a_mask a_data b_mask b_data bias_mask bias_data rvalid dr_mask dr_data`. A/B masks are byte lanes, the BIAS mask is word lanes, the DR mask is bytes |
| `meta.json` | data seed, generator, cycle, conflict, clear and reset counts |

Lines starting with `#` are comments (each file has a header line).

## 2. Checkers

All checkers run in every TC. A scoreboard failure prints a `FAIL` line and counts in `errors`. An SVA checker failure calls `sva_fail()`, which counts in `sva_errors`. The TB adds `sva_errors` to `errors` before the verdict, so an SVA failure fails the test on every simulator.

### Scoreboard (`api/spm_tb_scoreboard.svh`, `api/spm_tb_driver.svh`)

| ID | Check | Spec |
|---|---|---|
| CHK-RDY | `o_dw_ready` = `o_dr_ready` = 1 in every cycle | sec 1, D-28 |
| CHK-RV | `o_dr_rvalid` equals the model in every cycle: 1 exactly one cycle after an accepted read, 0 after `i_soft_clr` or during reset | table 7-1, sec 8 |
| CHK-DR | `o_dr_rdata` on known bytes when `o_dr_rvalid` = 1 | tables 5-3, 7-1 |
| CHK-A | `o_a_rd_data` on known lanes, one cycle after `i_a_rd_en` | sec 5 (compute access), table 7-1 |
| CHK-B | `o_b_rd_data` on known lanes, one cycle after `i_b_rd_en` | sec 5, table 7-1 |
| CHK-BIAS | `o_bias_rd_data` on known lanes, one cycle after `i_bias_rd_en` | sec 5, table 7-1 |
| CHK-RST | When `rst_n` falls mid-cycle, `o_dr_rvalid` is 0 one ns later (asynchronous) | sec 8 (D-21) |

Write correctness (DMA writes, C row writes, byte enables, lost writes) is checked through the later reads of the same words.

### SVA checker (`sva/`)

The rules are disabled during reset and while `proto_chk_en` = 0 (power-on reset).

| ID | Rule | Checks | Spec |
|---|---|---|---|
| AS-01 | `i_dw_valid` → `i_dw_buf` ≠ 3, address < 256 (A, B) or < 32 (BIAS) | stimulus | sec 8 |
| AS-02 | (`i_comp_active` ∧ (sub-bank or bank-level conflict)) = `xc` | stimulus vs label | sec 8, D-12 |
| AS-03 | Compute-side enable → `i_comp_active` | stimulus | sec 8 |
| AS-04 | `i_a_rd_row`, `i_b_rd_col`, `i_bias_rd_col`, `i_c_wr_col` multiple of 8 when enabled | stimulus | sec 8 |
| AS-05 | `o_dw_ready` ∧ `o_dr_ready`; `o_dr_rvalid` = accepted read (no clear) of the previous cycle | DUT | sec 8 |
| AS-06 | INT8 row write → `i_c_wr_data[255:64]` = 0 | stimulus | sec 8 |
| BB-01 | No X on `o_dw_ready`, `o_dr_ready`, `o_dr_rvalid` | DUT | — |
| BB-02 | Compute banks unchanged while `i_comp_active` stays 1 | stimulus | table 3-1 |
| BB-03 | `o_dr_rvalid` = 0 at every rising edge during reset | DUT | sec 8 |

At the end of a test, `print_cov_summary()` prints two `[COV]` lines with hit counts: DMA writes per buffer and bank, DMA reads per bank, compute reads per buffer and bank, C writes per format and bank, partial and empty masks, all six ports in one cycle, BIAS write into the compute BIAS bank, conflict cycles (all, shared sub-bank), read right after write (A/B/BIAS, C), soft clear with a read or while `rvalid`, resets, reset while `rvalid`.

The RTL assertions AS-01 … AS-06 also run in every simulation. They print in the log, but only the TB checker counts toward PASS/FAIL.

## 3. Testcases

Each directed `tc.sv` plays its stimulus, then checks with `expect_cov` / `check_eq_int` that the scenario reached what it is meant to cover.

| TC ID | Checklist | Pass condition | Spec |
|---|---|---|---|
| TC_SPM_001 | Basic flow, bank 0: DMA loads A, B (8 × 8), BIAS (8); 8 A/B vector reads, 1 bias read, 8 INT32 C rows; DMA reads 64 C words | Every read exact 1 cycle later; data = model | fig 7-1, table 7-1 |
| TC_SPM_002 | Full A/B/BIAS map: DMA writes all 256 + 256 + 32 words of both banks, compute reads every (i0, k), (k, j0), j0 of bank 0 then bank 1 | All lanes match: sub-bank mapping, local address, byte lane k[1:0], lane order of B | tables 4-1, 5-1, 5-3 |
| TC_SPM_003 | Full C map INT32: all 128 row segments of a bank, DMA reads all 1024 words; both banks | All words match | tables 4-1, 5-1 |
| TC_SPM_004 | C byte enables: INT8 rows with random, edge (0x00, 0xFF, 0x0F, 0xF0, 0x01, 0x80) masks over an INT32 background; INT32 partial and empty masks; INT8 on unwritten words of bank 1 | Masked-off bytes and words keep their old value; written ones match | table 3-1 (`i_c_wr_mask`), sec 5 |
| TC_SPM_005 | Ping-pong: 2 × 544 cycles with all six ports active; compute on bank b, DMA on bank 1 − b, then swap (phase 1 reads what DMA wrote in phase 0) | No data error on either side; `all6` ≥ 1088 | sec 1, table 3-2 |
| TC_SPM_006 | Back-to-back: DMA write at t, compute read of the same word at t + 1; two writes, last wins; output select registers (k[1:0], bank, sub-bank) changing every cycle; compute bank switched right after a read; C write at t, DMA read at t + 1 (INT32, INT8) | New data visible at t + 1; data of the read cycle's bank | table 7-1, sec 8 (implementation) |
| TC_SPM_007 | Bank sharing: DMA writes BIAS into the compute BIAS bank while bias reads are off (POST_EN = 0), next job reads it; DMA writes A bank 1 while B computes on bank 1, and the reverse | AS-02 never fires; data correct | sec 5 (BIAS exception), AS-02 |
| TC_SPM_008 | D-12: 8 cycles of DMA and compute on the same bank while COMPUTE — 5 on a shared sub-bank (A, B, BIAS read vs DMA write; INT32, INT8 C write vs DMA read), 3 bank-level only; then read back | DMA write lands, DMA read returns the old word, C write to the shared sub-bank lost, other sub-banks written; conflict count = 8, shared = 5; RTL AS-02 reports each one (13 lines expected) | D-12, AS-02 |
| TC_SPM_009 | Soft clear in the cycle of a DMA read (6 positions) and with no read; soft clear during compute reads; `rst_n` low while `rvalid` = 1 and with reads requested; one-cycle reset right after a read | No `rvalid` for a cleared or reset read; compute data unaffected; RAM content read back unchanged after reset | sec 8 (reset), D-21 |
| random_s101 … s103 | Prefill of both banks, then about 2000 cycles of legal random traffic: phases of 5 … 150 cycles, random compute banks (changed in the idle cycle after a phase), 80 % COMPUTE, ports active 60 … 70 %, INT32 / INT8, full / partial / empty masks, 2 % soft clear, rare resets | All checkers | — |

### Requirement coverage

| Requirement | TCs |
|---|---|
| Logical layouts and sub-bank mapping (A, B, BIAS, C INT32/INT8) | TC_SPM_002, TC_SPM_003, TC_SPM_004, all |
| Read latency 1, write visible at t + 1 | all; TC_SPM_006 |
| Byte / word enables of C | TC_SPM_004, random |
| Two banks used at once, all ports every cycle | TC_SPM_005, random |
| BIAS bank exception (POST_EN = 0) | TC_SPM_007, random |
| D-12 port arbitration (DMA wins) | TC_SPM_008 |
| `o_dr_rvalid`: soft clear, asynchronous reset; RAM not reset | TC_SPM_009, random |
| No backpressure | all (CHK-RDY, AS-05) |
| AS-01, AS-03, AS-04, AS-06 (user rules) | TB SVA checker on the stimulus, all TCs; generator `legal()` |
| AS-02 | TC_SPM_008 (expected fire); must not fire elsewhere |
| P ≠ 8 elaboration check | lint with `-GP=4` (not a simulation TC) |
| Synchronous-read RAM template, no combinational path from `*_rd_en` to data | review of RTL (not a simulation TC) |

### Mutation check

Ten RTL faults were injected one at a time (Questa, pat + random lists). Every one fails at least one TC.

| Mutation | Failing TCs |
|---|---|
| M1 A byte select reversed | 7 directed, 3 random |
| M2 A bank select not registered | TC_SPM_006, 3 random |
| M3 B lane halves swapped | 6 directed, 3 random |
| M4 C INT8 packed word swapped | 3 directed, 3 random |
| M5 C INT8 j0 sub-bank hit ignored | 2 directed, 3 random |
| M6 C port mux: compute wins | TC_SPM_008 |
| M7 `o_dr_rvalid` ignores soft clear | TC_SPM_009, 3 random |
| M8 BIAS DMA local address | 7 directed, 3 random |
| M9 C INT32 mask ignored | TC_SPM_004, 3 random |
| M10 `o_dr_rvalid` reset synchronous | TC_SPM_009, 1 random |

## 4. Running

```sh
# data for directed TCs (tc.sv is kept) and new random TCs
python3 model/gen/gen_local_sram_tc.py --preset all --force
make gen-tc GEN=model/gen/gen_local_sram_tc.py GEN_ARGS="--seed 201 --count 2 --cycles 3000"

# one TC; +VERBOSE=0 prints only FAIL lines
make sim SIM=verilator TB=tb_gemm_local_sram TC=unit/local_sram/TC_SPM_001
make sim TB=tb_gemm_local_sram TC=unit/local_sram/random_s101 PLUSARGS="+VERBOSE=0"

# regression
make regress LIST=local_sram/pat SIM=verilator
make regress LIST=local_sram/random SIM=questa
```

## 5. Notes and limits

- **TC_SPM_008 on Verilator.** It needs `PLUSARGS=+verilator+error+limit+100` (set in `pat.list`), because Verilator stops at the first assertion error. Questa reports the 13 RTL AS-02 errors and continues.
- **RTL assertions are not counted.** The TB checker repeats AS-01 … AS-06 and counts them; AS-02 is checked against the `xc` label so TC_SPM_008 can pass.
- **Unknown content is not compared.** Bytes never written and compute lanes that lost their sub-bank (D-12) are masked. The spec allows X there.
- **Reset cycles in the stimulus are idle** except for DMA read requests (to check that no `rvalid` follows). Compute reads during reset are not exercised.
- **Coverage is counters, not covergroups.** The `[COV]` lines and the cover properties report hits. There is no merged coverage database.
- **Fixed P and NB.** P = 8 and NB = 2 are the only supported values (D-04, D-09).
