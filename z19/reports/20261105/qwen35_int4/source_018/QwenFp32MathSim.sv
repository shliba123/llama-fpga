`timescale 1ns/1ps
// Additional arithmetic surrogates; each primitive has separate vendor tests.
module QwenFp32MathSim #(parameter LAT=20,parameter OP=0)(
 input wire aclk,s_axis_a_tvalid,s_axis_b_tvalid,input wire [31:0] s_axis_a_tdata,s_axis_b_tdata,
 output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 import "DPI-C" function int unsigned qwen_fp_div(input int unsigned a,b);
 import "DPI-C" function int unsigned qwen_fp_exp(input int unsigned a);
 import "DPI-C" function int unsigned qwen_fp_rsqrt(input int unsigned a);
 import "DPI-C" function int unsigned qwen_fp_log(input int unsigned a);
 reg [LAT-1:0] valid=0;reg [31:0] data[0:LAT-1];integer i;
 assign m_axis_result_tvalid=valid[LAT-1];assign m_axis_result_tdata=data[LAT-1];
 always @(posedge aclk)begin
  valid<={valid[LAT-2:0],s_axis_a_tvalid && s_axis_b_tvalid};
  if(s_axis_a_tvalid && s_axis_b_tvalid)
   case(OP)0:data[0]<=qwen_fp_exp(s_axis_a_tdata);1:data[0]<=qwen_fp_div(s_axis_a_tdata,s_axis_b_tdata);2:data[0]<=qwen_fp_rsqrt(s_axis_a_tdata);3:data[0]<=qwen_fp_log(s_axis_a_tdata);endcase
  for(i=1;i<LAT;i=i+1)data[i]<=data[i-1];
 end
endmodule
module fp32exp20(input wire aclk,s_axis_a_tvalid,input wire [31:0] s_axis_a_tdata,output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32MathSim #(.LAT(20),.OP(0)) impl(.s_axis_b_tvalid(1'b1),.s_axis_b_tdata(32'd0),.*);
endmodule
module fp32div28(input wire aclk,s_axis_a_tvalid,s_axis_b_tvalid,input wire [31:0] s_axis_a_tdata,s_axis_b_tdata,output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32MathSim #(.LAT(28),.OP(1)) impl(.*);
endmodule
module fp32rsqrt32(input wire aclk,s_axis_a_tvalid,input wire [31:0] s_axis_a_tdata,output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32MathSim #(.LAT(32),.OP(2)) impl(.s_axis_b_tvalid(1'b1),.s_axis_b_tdata(32'd0),.*);
endmodule
module qwen_fp32log(input wire aclk,s_axis_a_tvalid,input wire [31:0] s_axis_a_tdata,output wire m_axis_result_tvalid,output wire [31:0] m_axis_result_tdata);
 QwenFp32MathSim #(.LAT(32),.OP(3)) impl(.s_axis_b_tvalid(1'b1),.s_axis_b_tdata(32'd0),.*);
endmodule
module fp32acc22(input wire aclk,aresetn,s_axis_a_tvalid,s_axis_a_tlast,input wire [31:0] s_axis_a_tdata,
 output wire m_axis_result_tvalid,m_axis_result_tlast,output wire [31:0] m_axis_result_tdata);
 import "DPI-C" function real qwen_fp_to_real(input int unsigned a);
 import "DPI-C" function int unsigned qwen_fp_from_real(input real a);
 real total=0.0;real current;
 reg [21:0] valid=0,last=0;reg [31:0] data[0:21];integer i;
 assign m_axis_result_tvalid=valid[21];assign m_axis_result_tlast=last[21];assign m_axis_result_tdata=data[21];
 always @(posedge aclk)begin
  if(!aresetn)begin total<=0.0;valid<=0;last<=0;end
  else begin
   valid<={valid[20:0],s_axis_a_tvalid};last<={last[20:0],s_axis_a_tlast};
   if(s_axis_a_tvalid)begin current=total+qwen_fp_to_real(s_axis_a_tdata);data[0]<=qwen_fp_from_real(current);total<=s_axis_a_tlast ? 0.0 : current;end
   for(i=1;i<22;i=i+1)data[i]<=data[i-1];
  end
 end
endmodule

module qwen_fp32norm_acc(input wire aclk,aresetn,s_axis_a_tvalid,s_axis_a_tlast,input wire [31:0] s_axis_a_tdata,
 output wire m_axis_result_tvalid,m_axis_result_tlast,output wire [31:0] m_axis_result_tdata);
 // Wide accumulator surrogate; control waits on valid rather than fixed latency.
 fp32acc22 impl(.*);
endmodule
