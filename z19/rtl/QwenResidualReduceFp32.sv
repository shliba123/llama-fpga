`timescale 1ns/1ps
// Aligned tuple reduction: (core0_partial + core1_partial) + residual.
// Upstream owns inter-core transport/index join; this kernel preserves its tag.
module QwenResidualReduceFp32(
 input logic clk,reset,in_valid,output logic in_ready,
 input logic [31:0] core0_data,core1_data,residual_data,input logic [9:0] in_index,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [9:0] out_index
);
 logic [5:0] drain,credits,count;logic [4:0] wr,rd;
 logic [31:0] residual_delay[0:10];logic [9:0] index_delay[0:21];logic [41:0] fifo[0:31];
 wire accept=in_valid && in_ready;
 wire sum_valid,result_valid;wire [31:0] sum_data,result_data;
 wire push=result_valid && drain==0 && !reset;wire pop=out_valid && out_ready;
 assign in_ready=drain==0 && credits<32 && !reset;
 assign out_valid=count!=0 && !reset;assign out_data=fifo[rd][31:0];assign out_index=fifo[rd][41:32];
 fp32add11 sum(.aclk(clk),.s_axis_a_tvalid(accept),.s_axis_a_tdata(core0_data),
  .s_axis_b_tvalid(accept),.s_axis_b_tdata(core1_data),.m_axis_result_tvalid(sum_valid),.m_axis_result_tdata(sum_data));
 fp32add11 residual(.aclk(clk),.s_axis_a_tvalid(sum_valid),.s_axis_a_tdata(sum_data),
  .s_axis_b_tvalid(sum_valid),.s_axis_b_tdata(residual_delay[10]),.m_axis_result_tvalid(result_valid),.m_axis_result_tdata(result_data));
 integer i;
 always_ff @(posedge clk)begin
  residual_delay[0]<=residual_data;for(i=1;i<11;i=i+1)residual_delay[i]<=residual_delay[i-1];
  index_delay[0]<=in_index;for(i=1;i<22;i=i+1)index_delay[i]<=index_delay[i-1];
  if(reset)begin drain<=32;credits<=0;count<=0;wr<=0;rd<=0;end
  else if(drain!=0)begin drain<=drain-1'b1;end
  else begin
   case({accept,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(push)begin fifo[wr]<={index_delay[21],result_data};wr<=wr+1'b1;end
   if(pop)rd<=rd+1'b1;
  end
 end
endmodule
