`timescale 1ns/1ps
// Registered signed integer * 2^activation_exponent, then FP32 weight scale.
// Conversion is RNE. No output backpressure: caller reserves result capacity.
module QwenIntScaleFp32(
 input logic clk,reset,input logic in_valid,output logic in_ready,
 input logic signed [31:0] in_sum,input logic signed [8:0] in_exponent,
 input logic [31:0] in_scale,input logic in_last,
 output logic out_valid,output logic [31:0] out_data,output logic out_last
);
 logic [31:0] magnitude1,magnitude2,scale1,scale2,scale3,converted;
 logic sign1,sign2;logic signed [8:0] exponent1,exponent2;
 logic [5:0] highest2;logic [2:0] valid,last;logic [7:0] mul_last;logic [4:0] drain;
 wire result_valid;wire [31:0] result_data;
 function automatic [5:0] highest(input logic [31:0] magnitude);
  integer i;begin highest=0;for(i=0;i<32;i=i+1)if(magnitude[i])highest=6'(i);end
 endfunction
 function automatic [31:0] right_rne(input logic [31:0] magnitude,input integer shift);
  logic [31:0] quotient,remainder,halfway;
  begin
   quotient=0;remainder=0;halfway=0;
   if(shift<=0)quotient=magnitude;
   else if(shift<32)begin
    quotient=magnitude>>shift;remainder=magnitude&((32'd1<<shift)-1'b1);halfway=32'd1<<(shift-1);
    if(remainder>halfway || (remainder==halfway && quotient[0]))quotient=quotient+1'b1;
   end
   right_rne=quotient;
  end
 endfunction
 function automatic [31:0] encode(input logic [31:0] magnitude,input logic signbit,input logic [5:0] high,input logic signed [8:0] exponent);
  integer actual,shift;logic [31:0] significant;logic [7:0] biased;
  begin
   actual=int'(high)+int'(exponent);significant=0;biased=0;
   if(magnitude==0)encode=0;
   else if(actual < -126)begin
    shift=int'(exponent)+149;
    significant=shift>=0 ? magnitude<<shift : right_rne(magnitude,-shift);
    encode={signbit,significant[30:0]};
   end else begin
    shift=int'(high)-23;
    significant=shift>0 ? right_rne(magnitude,shift) : magnitude<<(-shift);
    if(significant[24])begin significant=significant>>1;actual=actual+1;end
    biased=8'(actual+127);
    encode=actual>127 ? {signbit,8'hff,23'd0} : {signbit,biased,significant[22:0]};
   end
  end
 endfunction
 assign in_ready=!reset && drain==0;
 assign out_valid=result_valid && !reset && drain==0;
 assign out_data=result_data;assign out_last=mul_last[7];
 fp32mul8 rescale(.aclk(clk),.s_axis_a_tvalid(valid[2]),.s_axis_a_tdata(converted),
 .s_axis_b_tvalid(valid[2]),.s_axis_b_tdata(scale3),.m_axis_result_tvalid(result_valid),.m_axis_result_tdata(result_data));
 always_ff @(posedge clk)begin
  magnitude1<=in_sum[31] ? -$unsigned(in_sum) : $unsigned(in_sum);sign1<=in_sum[31];exponent1<=in_exponent;scale1<=in_scale;
  highest2<=highest(magnitude1);magnitude2<=magnitude1;sign2<=sign1;exponent2<=exponent1;scale2<=scale1;
  converted<=encode(magnitude2,sign2,highest2,exponent2);scale3<=scale2;
  if(reset)begin valid<=0;last<=0;mul_last<=0;drain<=16;end
  else begin
   if(drain!=0)drain<=drain-1'b1;
   valid<={valid[1:0],in_valid && in_ready};last<={last[1:0],in_last};mul_last<={mul_last[6:0],last[2]};
  end
 end
endmodule
