`timescale 1ns/1ps
// Qwen3.5-0.8B headDim=256, rotaryDim=64. Half-split rotation (not adjacent pairs).
// Load kind0 vector[256],kind1 cos[64],kind2 sin[64]. Coefficients include position.
module QwenPartialRoPEFp32(
 input logic clk,reset,
 input logic load_valid,output logic load_ready,input logic [1:0] load_kind,input logic [7:0] load_index,input logic [31:0] load_data,
 input logic start,output logic start_ready,
 output logic out_valid,input logic out_ready,output logic [7:0] out_index,output logic [31:0] out_data,output logic done
);
 logic busy,issuing;logic [7:0] index;
 logic [31:0] vector[0:255],cosine[0:63],sine[0:63];
 logic [5:0] drain,wr,rd;logic [6:0] credits,count;
 logic [18:0] valid_delay;logic [7:0] tag_delay[0:18];logic [31:0] pass_delay[0:18];
 logic [7:0] fifo_index[0:63];logic [31:0] fifo_data[0:63];
 wire issue=issuing && credits<64;
 wire rotate=issue && index<64;
 wire [31:0] pair_value=vector[index ^ 8'd32];
 wire [31:0] signed_pair=index<32 ? pair_value ^ 32'h80000000 : pair_value;
 wire m0_valid,m1_valid,sum_valid;wire [31:0] m0_data,m1_data,sum_data;
 wire pop=out_valid && out_ready;
 wire push=valid_delay[18] && drain==0 && !reset;
 assign load_ready=!busy && !start;
 assign start_ready=!busy && drain==0;
 assign out_valid=count!=0 && !reset;assign out_index=fifo_index[rd];assign out_data=fifo_data[rd];
 fp32mul8 cos_mul(.aclk(clk),.s_axis_a_tvalid(rotate),.s_axis_a_tdata(vector[index]),.s_axis_b_tvalid(rotate),.s_axis_b_tdata(cosine[index[5:0]]),.m_axis_result_tvalid(m0_valid),.m_axis_result_tdata(m0_data));
 fp32mul8 sin_mul(.aclk(clk),.s_axis_a_tvalid(rotate),.s_axis_a_tdata(signed_pair),.s_axis_b_tvalid(rotate),.s_axis_b_tdata(sine[index[5:0]]),.m_axis_result_tvalid(m1_valid),.m_axis_result_tdata(m1_data));
 fp32add11 sum(.aclk(clk),.s_axis_a_tvalid(m0_valid),.s_axis_a_tdata(m0_data),.s_axis_b_tvalid(m1_valid),.s_axis_b_tdata(m1_data),.m_axis_result_tvalid(sum_valid),.m_axis_result_tdata(sum_data));
 integer j;
 always_ff @(posedge clk)begin
  if(load_valid && load_ready)case(load_kind)
   0:vector[load_index]<=load_data;1:cosine[load_index[5:0]]<=load_data;2:sine[load_index[5:0]]<=load_data;default:begin end
  endcase
  tag_delay[0]<=index;pass_delay[0]<=vector[index];
  for(j=1;j<19;j=j+1)begin tag_delay[j]<=tag_delay[j-1];pass_delay[j]<=pass_delay[j-1];end
  if(reset)begin busy<=0;issuing<=0;index<=0;drain<=32;credits<=0;count<=0;wr<=0;rd<=0;done<=0;valid_delay<=0;end
  else begin
   done<=0;valid_delay<={valid_delay[17:0],issue};if(drain!=0)drain<=drain-1'b1;
   case({issue,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(start && start_ready)begin busy<=1;issuing<=1;index<=0;end
   if(issue)begin if(index==255)issuing<=0;else index<=index+1'b1;end
   if(push)begin fifo_index[wr]<=tag_delay[18];fifo_data[wr]<=tag_delay[18]<64 ? sum_data : pass_delay[18];wr<=wr+1'b1;end
   if(pop)begin rd<=rd+1'b1;if(out_index==255)begin busy<=0;done<=1;end end
  end
 end
endmodule
