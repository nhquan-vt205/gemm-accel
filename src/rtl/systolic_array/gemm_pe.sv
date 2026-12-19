// =============================================================================
// gemm_pe.sv — processing element (PE) of the output-stationary systolic array
// Spec : docs/modules/systolic_array/gemm_systolic_array_spec.pdf, section 5.1 (gemm_pe)
// =============================================================================
module gemm_pe (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        i_clr,
  // ---- input from left PE
  input  logic [7:0]  i_a,
  input  logic        i_vld,
  input  logic        i_first,
  input  logic        i_last,
  // ---- input from above PE 
  input  logic [7:0]  i_b,
  // ---- output for right PE
  output logic [7:0]  o_a,
  output logic        o_vld,
  output logic        o_first,
  output logic        o_last,
  // ---- output for below PE
  output logic [7:0]  o_b,
  // ---- output for drain block
  output logic [31:0] o_res
);

// combinational logic block out signals 
logic         res_acpt;
logic  [31:0] next_acc;
logic  [31:0] prod;
logic  [31:0] sum;

// sequential logic block for accumulator
logic  [31:0] acc;
logic  [31:0] res;

// delay reg for output flag
logic         vld_dly;
logic         first_dly;
logic         last_dly;
logic  [7:0]  a_dly;
logic  [7:0]  b_dly;

// combinational logic block for output signals
assign prod = $signed(i_a) * $signed(i_b);
assign sum  = i_first ? prod : (acc + prod);
always_comb begin
  next_acc = i_vld ? sum : acc;
  res_acpt = i_last & i_vld;
end

// sequential logic block for accumulator
always_ff @(posedge clk) begin
  acc <= next_acc;
  a_dly <= i_a;
  b_dly <= i_b;
  if (res_acpt) begin
    res <= sum;
  end else begin
    res <= res;
  end
end

// sequential logic block for output signals
always_ff @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    vld_dly   <= 1'b0;
    first_dly <= 1'b0;
    last_dly  <= 1'b0;
  end else begin
    if (i_clr) begin
      vld_dly   <= 1'b0;
      first_dly <= 1'b0;
      last_dly  <= 1'b0;
    end else begin
      vld_dly   <= i_vld;
      first_dly <= i_first;
      last_dly  <= i_last;
    end
  end
end  

// output signals
assign o_a     = a_dly;
assign o_b     = b_dly;
assign o_vld   = vld_dly;
assign o_first = first_dly;
assign o_last  = last_dly;
assign o_res   = res;

endmodule
