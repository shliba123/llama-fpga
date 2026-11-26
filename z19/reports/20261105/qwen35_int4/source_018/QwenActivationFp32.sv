`timescale 1ns/1ps
// Pipelined FP32 sigmoid / SiLU, using existing exp20/add11/div28 IPs.
// Credit accounting reserves a FIFO slot for every in-flight input.
module QwenActivationFp32 (
 input logic clk,reset,
 input logic input_valid,output logic input_ready,input logic sigmoid,
 input logic [31:0] input_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data
);
 logic [6:0] drain,credits,count;
 logic [5:0] wr,rd;
 logic [31:0] fifo[0:63];
 logic [31:0] numerator[0:30];
 wire accept=input_valid && input_ready;
 wire exp_valid,add_valid,div_valid;
 wire [31:0] exp_data,add_data,div_data;
 wire pop=out_valid && out_ready;
 wire push=div_valid && drain==0 && !reset;
 assign input_ready=!reset && drain==0 && credits<64;
 assign out_valid=count!=0 && !reset;
 assign out_data=fifo[rd];
 fp32exp20 exponent(.aclk(clk),.s_axis_a_tvalid(accept),.s_axis_a_tdata(input_data ^ 32'h80000000),
  .m_axis_result_tvalid(exp_valid),.m_axis_result_tdata(exp_data));
 fp32add11 add_one(.aclk(clk),.s_axis_a_tvalid(exp_valid),.s_axis_a_tdata(exp_data),
  .s_axis_b_tvalid(exp_valid),.s_axis_b_tdata(32'h3f800000),.m_axis_result_tvalid(add_valid),.m_axis_result_tdata(add_data));
 fp32div28 divide(.aclk(clk),.s_axis_a_tvalid(add_valid),.s_axis_a_tdata(numerator[30]),
  .s_axis_b_tvalid(add_valid),.s_axis_b_tdata(add_data),.m_axis_result_tvalid(div_valid),.m_axis_result_tdata(div_data));
 integer j;
 always_ff @(posedge clk)begin
  numerator[0]<=sigmoid ? 32'h3f800000 : input_data;
  for(j=1;j<31;j=j+1)numerator[j]<=numerator[j-1];
  if(reset)begin drain<=64;credits<=0;count<=0;wr<=0;rd<=0;end
  else if(drain!=0)begin drain<=drain-1'b1;credits<=0;count<=0;wr<=0;rd<=0;end
  else begin
   case({accept,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(push)begin fifo[wr]<=div_data;wr<=wr+1'b1;end
   if(pop)rd<=rd+1'b1;
  end
 end
endmodule
