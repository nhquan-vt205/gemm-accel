"""Khai báo các hình waveform. Mỗi tín hiệu: 'đường_dẫn|r=radix,l=nhãn';
'-Tên' là một dòng divider. Đường dẫn nối sau 'scope'."""

RF = dict(tb='tb_gemm_register_file', scope='/tb_gemm_register_file/dut/')
SPECS = {}

SPECS['rf_tc004_start'] = dict(RF, tc='unit/register_file/TC_RF_004', t0='0ns', t1='320ns',
    cur=[('START 1', '85ns'), ('START 2', '235ns')], sig=[
    'clk', '-AW/W',
    's_axi_awvalid', 's_axi_awready', 's_axi_wvalid', 's_axi_wready',
    '-Commit', 'wr_fire', 'wr_addr|r=hex', 's_axi_bvalid', 's_axi_bready',
    '-FSM', 'u_regs/desc_ptr|r=hex,l=desc_ptr', 'o_start_pulse', 'o_cfg_desc_ptr|r=hex',
    'busy_flag', 'i_done_pulse',
    '-Read', 's_axi_arvalid', 's_axi_arready', 's_axi_rvalid', 's_axi_rdata|r=hex'])

SPECS['rf_tc013_awskew'] = dict(RF, tc='unit/register_file/TC_RF_013', t0='20ns', t1='340ns', sig=[
    'clk', '-AW/W', 's_axi_awvalid', 's_axi_awready', 's_axi_awaddr|r=hex,l=s_axi_awaddr',
    's_axi_wvalid', 's_axi_wready', 's_axi_wdata|r=hex',
    '-Commit', 'wr_fire', 'wr_addr|r=hex', 'wr_data|r=hex', 's_axi_bvalid'])
SPECS['rf_tc014_bstall'] = dict(RF, tc='unit/register_file/TC_RF_014', t0='20ns', t1='190ns', sig=[
    'clk', '-AW/W', 's_axi_awvalid', 's_axi_awready', 's_axi_wvalid', 's_axi_wready', 's_axi_wdata|r=hex',
    '-B', 's_axi_bvalid', 's_axi_bready', '-Commit', 'wr_fire', 'wr_data|r=hex',
    '-Read', 's_axi_arvalid', 's_axi_rvalid', 's_axi_rdata|r=hex'])
SPECS['rf_tc016_throughput'] = dict(RF, tc='unit/register_file/TC_RF_016', t0='20ns', t1='450ns', sig=[
    'clk', '-Write', 's_axi_awvalid', 's_axi_awready', 's_axi_wvalid', 's_axi_bvalid', 's_axi_bready',
    'wr_fire', 'wr_data|r=hex', '-Read', 's_axi_arvalid', 's_axi_arready', 's_axi_rvalid', 's_axi_rdata|r=hex'])
SPECS['rf_tc009_softreset'] = dict(RF, tc='unit/register_file/TC_RF_009', t0='80ns', t1='360ns', sig=[
    'clk', '-Control', 'o_start_pulse', 'i_done_pulse', 'i_soft_busy', 'i_soft_clr', 'busy_flag',
    'u_regs/status|r=hex,l=status', 'u_regs/desc_ptr|r=hex,l=desc_ptr', 'o_cfg_desc_ptr|r=hex',
    '-Read', 's_axi_arvalid', 's_axi_arready', 's_axi_rvalid', 's_axi_rdata|r=hex',
    '-PERF', 'i_perf_load', 'perf_total|r=unsigned', 'perf_load|r=unsigned'])
SPECS['rf_tc011_perfsat'] = dict(RF, tc='unit/register_file/TC_RF_011', t0='80ns', t1='400ns', sig=[
    'clk', '-Control', 'o_start_pulse', 'busy_flag', 'i_done_pulse',
    '-PERF', 'i_perf_load', 'i_perf_comp', 'i_perf_store',
    'perf_total|r=hex', 'perf_load|r=hex', 'perf_comp|r=hex', 'perf_store|r=hex',
    '-Read', 's_axi_rvalid', 's_axi_rdata|r=hex'])

FSM = dict(tb='tb_gemm_main_fsm', scope='/tb_gemm_main_fsm/')
SPECS['fsm_tc010_overlap'] = dict(FSM, tc='unit/main_fsm/TC_FSM_010', t0='11080ns', t1='11220ns',
    cur=[('LD+ST', '11115ns'), ('PE', '11125ns')], sig=[
    'clk', '-Read', 'rd_start', 'rd_dst|r=unsigned', 'rd_base|r=hex', 'rd_bank',
    '-Write', 'wr_start', 'wr_base|r=hex', 'wr_bank', '-Compute', 'pe_start', 'comp_bank_c',
    '-Overlap', 'perf_load', 'perf_comp', 'perf_store'])
SPECS['fsm_tc011_errors'] = dict(FSM, tc='unit/main_fsm/TC_FSM_011', t0='2230ns', t1='2340ns',
    cur=[('RD+WR', '2255ns'), ('PE done', '2275ns'), ('ERROR', '2295ns')], sig=[
    'clk', 'rd_base|r=hex', 'wr_base|r=hex', 'rd_error', 'wr_error', 'pe_busy', 'pe_done', 'wr_start',
    '-Report', 'err_pulse', 'err_code|r=unsigned', 'err_desc_addr|r=hex', 'desc_done_cnt|r=unsigned'])
SPECS['fsm_tc012_reset'] = dict(FSM, tc='unit/main_fsm/TC_FSM_012', t0='5800ns', t1='5930ns',
    cur=[('REQ', '5835ns'), ('ABORT', '5845ns'), ('WR err', '5875ns'), ('CLR', '5895ns')], sig=[
    'clk', 'soft_req', 'soft_busy', 'rd_busy', 'wr_busy', 'rd_abort', 'wr_abort', 'rd_done', 'wr_error',
    'soft_clr', 'done_pulse', 'err_pulse'])

DMA = dict(tb='tb_gemm_dma_engine', scope='/tb_gemm_dma_engine/dut/')
SPECS['dma_tc005_rd_timing'] = dict(DMA, tc='unit/dma_engine/TC_DMA_005', t0='40ns', t1='160ns',
    cur=[('start', '65ns'), ('AR hs', '85ns')], sig=[
    'clk', 'i_rd_start', 'o_rd_busy', 'o_rd_done', 'u_rd/state|r=hex,l=u_rd.state',
    '-AR', 'm_axi_arvalid', 'm_axi_arready', 'm_axi_araddr|r=hex', 'm_axi_arlen|r=unsigned',
    '-R', 'm_axi_rvalid', 'm_axi_rready', 'm_axi_rlast', 'm_axi_rdata|r=hex',
    '-SPM', 'o_spm_wr_valid', 'o_spm_wr_addr|r=unsigned', 'o_spm_wr_data|r=hex'])
SPECS['dma_tc005_wr_timing'] = dict(DMA, tc='unit/dma_engine/TC_DMA_005', t0='160ns', t1='290ns',
    cur=[('start', '175ns'), ('AW+RD0', '195ns')], sig=[
    'clk', 'i_wr_start', 'o_wr_busy', 'o_wr_done', 'u_wr/state|r=hex,l=u_wr.state',
    '-SPM', 'o_spm_rd_valid', 'o_spm_rd_addr|r=unsigned', 'i_spm_rd_rvalid', 'u_wfifo/cnt|r=unsigned,l=u_wfifo.cnt',
    '-AW', 'm_axi_awvalid', 'm_axi_awready', 'm_axi_awaddr|r=hex', 'm_axi_awlen|r=unsigned',
    '-W/B', 'm_axi_wvalid', 'm_axi_wready', 'm_axi_wlast', 'm_axi_wdata|r=hex', 'm_axi_bvalid'])
SPECS['dma_tc004_4k_split'] = dict(DMA, tc='unit/dma_engine/TC_DMA_004', t0='5700ns', t1='5800ns',
    cur=[('AR0', '5725ns'), ('AR1', '5755ns')], sig=[
    'clk', 'u_rd/state|r=hex,l=u_rd.state', 'u_agen_rd/seg_left|r=unsigned,l=u_agen_rd.seg_left',
    '-AR', 'm_axi_arvalid', 'm_axi_arready', 'm_axi_araddr|r=hex', 'm_axi_arlen|r=unsigned',
    '-R', 'm_axi_rvalid', 'm_axi_rready', 'm_axi_rlast',
    '-SPM', 'o_spm_wr_valid', 'o_spm_wr_addr|r=unsigned'])
SPECS['dma_tc006_wfifo_credit'] = dict(DMA, tc='unit/dma_engine/TC_DMA_006', t0='620ns', t1='790ns',
    cur=[('cnt=4', '675ns'), ('W pop', '765ns')], sig=[
    'clk', 'u_wr/state|r=hex,l=u_wr.state',
    '-SPM', 'o_spm_rd_valid', 'o_spm_rd_addr|r=unsigned', 'i_spm_rd_rvalid',
    'u_wfifo/cnt|r=unsigned,l=u_wfifo.cnt', 'u_wr/inflight|l=u_wr.inflight',
    '-W', 'm_axi_wvalid', 'm_axi_wready', 'm_axi_wdata|r=hex', 'm_axi_wlast'])
SPECS['dma_tc008_late_rlast'] = dict(DMA, tc='unit/dma_engine/TC_DMA_008', t0='1000ns', t1='1140ns',
    cur=[('discard', '1075ns'), ('rlast', '1115ns')], sig=[
    'clk', 'u_rd/state|r=hex,l=u_rd.state', 'u_rd/exp|r=unsigned,l=u_rd.exp', 'u_rd/got|r=unsigned,l=u_rd.got',
    'u_rd/err|l=u_rd.err', '-R', 'm_axi_rvalid', 'm_axi_rready', 'm_axi_rlast',
    '-SPM', 'o_spm_wr_valid', 'o_spm_wr_addr|r=unsigned', '-Status', 'o_rd_error', 'o_rd_busy'])
SPECS['dma_tc011_full_duplex'] = dict(DMA, tc='unit/dma_engine/TC_DMA_011', t0='6900ns', t1='7500ns',
    grid='50ns', cur=[('SLVERR', '6955ns'), ('rd_error', '7115ns'), ('wr_done', '7465ns')], sig=[
    'clk', '-Read', 'u_rd/state|r=hex,l=u_rd.state', 'm_axi_rvalid', 'm_axi_rready', 'm_axi_rresp|r=unsigned',
    'm_axi_rlast', 'o_rd_busy', 'o_rd_error',
    '-Write', 'u_wr/state|r=hex,l=u_wr.state', 'm_axi_awvalid', 'm_axi_awready', 'm_axi_wvalid', 'm_axi_wready',
    'm_axi_bvalid', 'o_wr_busy', 'o_wr_done', 'o_wr_error'])

VPU = dict(tb='tb_gemm_vpu', scope='/tb_gemm_vpu/dut/')
L0 = 'g_lane[0]/u_lane/'
SPECS['vpu_tc002_post_en'] = dict(VPU, tc='unit/vpu/TC_VPU_002', t0='40ns', t1='130ns',
    cur=[('row0 in', '65ns'), ('row0 wr', '105ns')], sig=[
    'clk', 'i_post_en', 'i_row_valid', 'i_row_idx|r=unsigned', 'o_bias_rd_en', 'o_bias_rd_col|r=unsigned',
    '-Lane 0', L0 + 'i_c|r=decimal,l=i_c', L0 + 'i_bias|r=decimal,l=i_bias', L0 + 'c1|r=decimal,l=c1',
    L0 + 'acc2|r=decimal,l=acc2', L0 + 'prod3|r=decimal,l=prod3', L0 + 'u_rq/o_y|r=decimal,l=o_y',
    '-Write C', 'vld1', 'vld2', 'vld3', 'o_c_wr_en', 'o_c_wr_fmt', 'o_c_wr_row|r=unsigned', 'lane_y_i8|r=hex'])
SPECS['vpu_tc002_bypass'] = dict(VPU, tc='unit/vpu/TC_VPU_002', t0='130ns', t1='220ns',
    cur=[('row0 in', '155ns'), ('row0 wr', '195ns')], sig=[
    'clk', 'i_post_en', 'i_row_valid', 'i_row_idx|r=unsigned', 'o_bias_rd_en',
    '-Lane 0', L0 + 'c1|r=decimal,l=c1', L0 + 'acc2|r=decimal,l=acc2', L0 + 'prod3|r=decimal,l=prod3',
    L0 + 'o_y|r=decimal,l=o_y',
    '-Write C', 'o_c_wr_en', 'o_c_wr_fmt', 'o_c_wr_row|r=unsigned'])
SPECS['vpu_tc004_extreme_d27'] = dict(VPU, tc='unit/vpu/TC_VPU_004', t0='40ns', t1='120ns',
    cur=[('c1', '65ns'), ('prod3', '85ns')], sig=[
    'clk', 'i_quant_m0|r=hex', 'i_quant_shift|r=unsigned', 'i_row_valid',
    '-Lane 0', L0 + 'c1|r=hex,l=c1', L0 + 'i_bias|r=hex,l=i_bias', L0 + 'acc2|r=hex,l=acc2',
    L0 + 'prod3|r=hex,l=prod3', L0 + 'u_rq/t|r=hex,l=u_rq.t', L0 + 'u_rq/y|r=hex,l=u_rq.y',
    L0 + 'u_rq/o_y|r=decimal,l=u_rq.o_y', '-Write C', 'o_c_wr_en', 'lane_y_i8|r=hex'])
SPECS['vpu_tc001_soft_clr'] = dict(VPU, tc='unit/vpu/TC_VPU_001', t0='420ns', t1='530ns',
    cur=[('full V1..V4', '475ns'), ('soft_clr', '485ns')], sig=[
    'clk', 'i_soft_clr', 'i_row_valid', 'i_row_idx|r=unsigned',
    '-Pipeline', 'vld1', 'vld2', 'vld3', 'row1|r=unsigned', 'row2|r=unsigned', 'row3|r=unsigned',
    '-Write C', 'o_c_wr_en', 'o_c_wr_row|r=unsigned'])
SPECS['vpu_tc007_mask_boundary'] = dict(VPU, tc='unit/vpu/TC_VPU_007', t0='1630ns', t1='1730ns',
    cur=[('mask in', '1665ns'), ('mask wr', '1705ns')], sig=[
    'clk', 'i_row_valid', 'i_row_idx|r=unsigned', 'i_row_col|r=unsigned', 'i_row_mask|r=hex',
    'o_bias_rd_col|r=unsigned', '-Metadata', 'mask1|r=hex', 'mask2|r=hex', 'mask3|r=hex',
    '-Write C', 'o_c_wr_en', 'o_c_wr_row|r=unsigned', 'o_c_wr_col|r=unsigned', 'o_c_wr_mask|r=hex'])

SPM = dict(tb='tb_gemm_local_sram', scope='/tb_gemm_local_sram/dut/')
SPECS['spm_pingpong'] = dict(SPM, tc='unit/local_sram/TC_SPM_005', t0='12165ns', t1='12265ns',
    cur=[('idle', '12205ns'), ('swap', '12215ns')], sig=[
    'clk', 'i_comp_active', 'i_comp_bank_a', 'i_comp_bank_c', 'i_a_rd_en', 'i_b_rd_en', 'i_bias_rd_en',
    'i_c_wr_en', 'i_c_wr_fmt', 'i_dw_valid', 'i_dw_buf|r=unsigned', 'i_dw_bank', 'i_dr_valid', 'i_dr_bank',
    'o_dr_rvalid'])

SA = dict(tb='tb_gemm_systolic_array', scope='/tb_gemm_systolic_array/dut/', tc='unit/systolic_array/TC_SA_002')
PE00 = 'u_grid/g_r[0]/g_c[0]/u_pe/'
SA_SIG = ['clk', 'i_pe_start', 'o_busy', 'o_a_rd_en', 'o_a_rd_k|r=unsigned', 'u_skew/vld_in|r=hex,l=u_skew.vld_in',
          PE00 + 'i_vld|l=PE(0,0).i_vld', PE00 + 'i_last|l=PE(0,0).i_last', 'u_drain/trig|r=hex,l=u_drain.trig',
          'o_row_valid', 'o_row_idx|r=unsigned', 'o_row_col|r=unsigned', 'o_pe_done']
SPECS['sa_32_start'] = dict(SA, t0='30ns', t1='560ns', grid='10ns', sig=SA_SIG)
SPECS['sa_32_end'] = dict(SA, t0='5070ns', t1='5420ns', grid='10ns', sig=SA_SIG)

TOP = dict(tb='tb_gemm_accel_top', scope='/tb_gemm_accel_top/dut/')
SPECS['top_tc002_job'] = dict(TOP, tc='top/TC_TOP_002', t0='0ns', t1='24000ns',
    cur=[('START', '165ns'), ('COMPUTE', '12235ns'), ('STORE', '17605ns'), ('DONE', '23435ns')], sig=[
    '-Control', 'start_pulse', 'desc_valid', 'done_pulse',
    '-LOAD', 'perf_load', 'rd_start', 'rd_dst|r=unsigned', 'm_axi_arvalid', 'm_axi_rvalid',
    '-COMPUTE', 'perf_comp', 'pe_start', 'pe_busy', 'row_valid', 'pe_done',
    '-STORE', 'perf_store', 'wr_start', 'm_axi_awvalid', 'm_axi_wvalid', 'm_axi_bvalid'])
SPECS['top_tc003_overlap'] = dict(TOP, tc='top/TC_TOP_003', t0='12600ns', t1='19400ns',
    cur=[('COMP 1', '12855ns'), ('LOAD 2', '13185ns'), ('3 phases', '18225ns')], sig=[
    '-Phase', 'perf_load', 'perf_comp', 'perf_store',
    '-Read engine', 'rd_start', 'rd_dst|r=unsigned', 'rd_bank', 'm_axi_rvalid',
    '-Compute engine', 'pe_start', 'pe_done', 'comp_bank_a', 'comp_bank_c', 'row_valid',
    '-Write engine', 'wr_start', 'wr_bank', 'm_axi_wvalid'])
