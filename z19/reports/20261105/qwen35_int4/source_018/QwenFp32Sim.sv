`timescale 1ns/1ps
// Arithmetic surrogate for Verilator. Actual IP tested separately under xsim.
module QwenFp32Sim #(parameter LAT=8, parameter ADD=0)(
 input wire aclk,s_axis_a_tvalid,s_axis_b_tvalid,
 input wire [31:0] s_axis_a_tdata,s_axis_b_tdata,
 output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 import "DPI-C" function int unsigned qwen_fp_mul(input int unsigned a,b);
 import "DPI-C" function int unsigned qwen_fp_add(input int unsigned a,b);
 reg [LAT-1:0] valid=0;reg [31:0] data[0:LAT-1];integer i;
 assign m_axis_result_tvalid=valid[LAT-1];assign m_axis_result_tdata=data[LAT-1];
 always @(posedge aclk)begin
  valid<={valid[LAT-2:0],s_axis_a_tvalid && s_axis_b_tvalid};
  if(s_axis_a_tvalid && s_axis_b_tvalid)
   data[0]<=ADD!=0 ? qwen_fp_add(s_axis_a_tdata,s_axis_b_tdata) : qwen_fp_mul(s_axis_a_tdata,s_axis_b_tdata);
  for(i=1;i<LAT;i=i+1)data[i]<=data[i-1];
 end
endmodule
module fp32mul8(input wire aclk,s_axis_a_tvalid,s_axis_b_tvalid,input wire [31:0] s_axis_a_tdata,s_axis_b_tdata,
 output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32Sim #(.LAT(8),.ADD(0)) impl(.*);
endmodule
module fp32add11(input wire aclk,s_axis_a_tvalid,s_axis_b_tvalid,input wire [31:0] s_axis_a_tdata,s_axis_b_tdata,
 output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32Sim #(.LAT(11),.ADD(1)) impl(.*);
endmodule
