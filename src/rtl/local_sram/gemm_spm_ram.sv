// =============================================================================
// gemm_spm_ram.sv — single-port synchronous RAM (one scratchpad sub-bank)
// Spec : docs/modules/local_sram/gemm_local_sram_spec.pdf, section "Module con" (table 6-1)
//
// Read latency 1: o_rdata is the RAM output register, loaded only by a read
// (i_en = 1, i_we = 0) and held otherwise. Written in the reference template so
// synthesis infers block RAM / LUTRAM with a synchronous read. No reset (D-21).
// =============================================================================
module gemm_spm_ram #(
  parameter int DEPTH = 32,
  parameter bit BE    = 1'b0,           // 1: byte enables used; 0: whole-word write
  localparam int AW   = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
  input  logic          clk,
  input  logic          i_en,
  input  logic          i_we,
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [3:0]    i_be,           // ignored when BE = 0
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [AW-1:0] i_addr,
  input  logic [31:0]   i_wdata,
  output logic [31:0]   o_rdata
);

logic [31:0] mem [DEPTH];

always_ff @(posedge clk) begin
  if (i_en) begin
    if (i_we) begin
      for (int e = 0; e < 4; e++) begin
        if (!BE || i_be[e]) begin
          mem[i_addr][8*e +: 8] <= i_wdata[8*e +: 8];
        end
      end
    end else begin
      o_rdata <= mem[i_addr];
    end
  end
end

endmodule
