`timescale 1ns/1ps
// Native GQA: four query heads share one K head, dimension256.
// Q is already normalized/RoPE-transformed. Stream K vectors in token order.
// Emits four FP32 scores per token, including scaling by1/sqrt(256).
module QwenAttentionDot4 #(parameter integer CONTEXT_BITS=10) (
 input logic clk,reset,
 input logic query_valid,output logic query_ready,input logic [1:0] query_head,
 input logic [7:0] query_index,input logic [31:0] query_data,
 input logic start,output logic start_ready,input logic [CONTEXT_BITS-1:0] tokens_minus_one,
 input logic key_valid,output logic key_ready,input logic [31:0] key_data,
 output logic out_valid,input logic out_ready,output logic [CONTEXT_BITS-1:0] out_index,
 output logic [127:0] out_scores,output logic done
);
 logic busy,receiving;logic [6:0] drain;logic [CONTEXT_BITS-1:0] last,token_index,result_index;
 logic [7:0] dimension;
 (* ram_style="block" *)logic [127:0] queries[0:255];
 logic [127:0] query_read;logic [31:0] key_delay;logic valid_delay,last_delay;
 logic [7:0] last_mul;
 wire accepted=key_valid && key_ready;
 wire [3:0] mul_valid,sum_valid,sum_last,scale_valid;
 wire [31:0] mul_data[0:3],sum_data[0:3],scale_data[0:3];
 logic [4:0] credits,count;logic [3:0] wr,rd;
 logic [127:0] fifo_scores[0:15];logic [CONTEXT_BITS-1:0] fifo_index[0:15];
 wire push=scale_valid[0] && busy && drain==0;
 wire pop=out_valid && out_ready;
 assign query_ready=!busy && !start;assign start_ready=!busy && drain==0;
 assign key_ready=receiving && (dimension!=0 || credits<16);
 assign out_valid=count!=0 && !reset;assign out_index=fifo_index[rd];assign out_scores=fifo_scores[rd];
 genvar head;
 generate for(head=0;head<4;head=head+1)begin : heads
  fp32mul8 product(.aclk(clk),.s_axis_a_tvalid(valid_delay),.s_axis_a_tdata(query_read[head*32+:32]),.s_axis_b_tvalid(valid_delay),.s_axis_b_tdata(key_delay),.m_axis_result_tvalid(mul_valid[head]),.m_axis_result_tdata(mul_data[head]));
  qwen_fp32norm_acc accumulate(.aclk(clk),.aresetn(!reset),.s_axis_a_tvalid(mul_valid[head] && busy),.s_axis_a_tdata(mul_data[head]),.s_axis_a_tlast(last_mul[7]),.m_axis_result_tvalid(sum_valid[head]),.m_axis_result_tdata(sum_data[head]),.m_axis_result_tlast(sum_last[head]));
  fp32mul8 scale(.aclk(clk),.s_axis_a_tvalid(sum_valid[head] && sum_last[head]),.s_axis_a_tdata(sum_data[head]),.s_axis_b_tvalid(sum_valid[head] && sum_last[head]),.s_axis_b_tdata(32'h3d800000),.m_axis_result_tvalid(scale_valid[head]),.m_axis_result_tdata(scale_data[head]));
 end endgenerate
 integer h;
 always_ff @(posedge clk)begin
  for(h=0;h<4;h=h+1)if(query_valid && query_ready && query_head==2'(h))queries[query_index][h*32+:32]<=query_data;
  query_read<=queries[dimension];key_delay<=key_data;
  if(reset)begin busy<=0;receiving<=0;drain<=64;last<=0;token_index<=0;result_index<=0;dimension<=0;valid_delay<=0;last_delay<=0;last_mul<=0;credits<=0;count<=0;wr<=0;rd<=0;done<=0;end
  else begin
   done<=0;if(drain!=0)drain<=drain-1'b1;
   valid_delay<=accepted;last_delay<=accepted && dimension==255;last_mul<={last_mul[6:0],last_delay};
   case({accepted && dimension==0,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(start && start_ready)begin busy<=1;receiving<=1;last<=tokens_minus_one;dimension<=0;token_index<=0;result_index<=0;end
   if(accepted)begin
    dimension<=dimension+1'b1;
    if(dimension==255)begin if(token_index==last)receiving<=0;else token_index<=token_index+1'b1;end
   end
   if(push)begin
    for(h=0;h<4;h=h+1)fifo_scores[wr][h*32+:32]<=scale_data[h];
    fifo_index[wr]<=result_index;wr<=wr+1'b1;result_index<=result_index+1'b1;
   end
   if(pop)begin rd<=rd+1'b1;if(out_index==last)begin busy<=0;done<=1;end end
  end
 end
endmodule
