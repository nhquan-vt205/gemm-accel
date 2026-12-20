// Vplan TC_SPM_006: back-to-back timing. DMA write at t and compute read of the same
// word at t + 1 (A, B, BIAS); two writes to one word (last wins); output select
// registers changing every cycle (k[1:0], bank, sub-bank); VPU write of C at t and
// DMA read of the same word at t + 1 (INT32 and INT8); compute bank switched in the
// cycle right after a read (data still from the bank of the read).
task automatic run_tc();
  run_stim();
  expect_cov("compute read right after DMA write", u_sva.cov_raw_ab, 48);
  expect_cov("DMA read right after C write", u_sva.cov_raw_c, 16);
endtask
