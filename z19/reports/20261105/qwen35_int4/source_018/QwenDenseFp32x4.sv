`timescale 1ns/1ps
// Exact FP32 reference GEMV,4weights/beat. Row-major weight stream; no AXI here.
// columns_minus_one counts128-bit beats (4FP32 elements), not scalar columns.
module QwenDenseFp32x4(
 input logic clk,reset,start,output logic start_ready,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 input logic weight_valid,output logic weight_ready,input logic [127:0] weight_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [16:0] out_index,output logic done
);
 logic busy,receiving;logic [6:0] drain;
 logic [9:0] column,last_column;logic [16:0] row,last_row,result_row;
 (* ram_style="block" *)logic [127:0] vector_mem[0:1023];
 logic [127:0] vector_read,weight_delay;logic valid_delay,last_delay;logic [7:0] last_mul;
 wire accept=weight_valid && weight_ready;
 wire [3:0] mul_valid,sum_valid,sum_last;wire [31:0] product[0:3],sum[0:3];
 wire [1:0] pair_valid;wire [31:0] pair_data[0:1];wire result_valid;wire [31:0] result_data;
 logic [4:0] credits,count;logic [3:0] wr,rd;
 logic [48:0] fifo[0:15];
 wire push=result_valid && busy && drain==0 && !reset;
 wire pop=out_valid && out_ready;
 assign start_ready=!busy && drain==0 && !reset;
 assign vector_ready=!busy && !start && !reset;
 assign weight_ready=receiving && (column!=0 || credits<16) && !reset;
 assign out_valid=count!=0 && !reset;assign out_data=fifo[rd][31:0];assign out_index=fifo[rd][48:32];
 genvar h;
 generate for(h=0;h<4;h=h+1)begin:lanes
  fp32mul8 mul(.aclk(clk),.s_axis_a_tvalid(valid_delay),.s_axis_a_tdata(vector_read[h*32+:32]),
   .s_axis_b_tvalid(valid_delay),.s_axis_b_tdata(weight_delay[h*32+:32]),.m_axis_result_tvalid(mul_valid[h]),.m_axis_result_tdata(product[h]));
  qwen_fp32norm_acc acc(.aclk(clk),.aresetn(!reset),.s_axis_a_tvalid(mul_valid[h] && busy),.s_axis_a_tdata(product[h]),.s_axis_a_tlast(last_mul[7]),
   .m_axis_result_tvalid(sum_valid[h]),.m_axis_result_tlast(sum_last[h]),.m_axis_result_tdata(sum[h]));
 end
 for(h=0;h<2;h=h+1)begin:pairs
  fp32add11 add(.aclk(clk),.s_axis_a_tvalid(sum_valid[h*2] && sum_last[h*2]),.s_axis_a_tdata(sum[h*2]),
   .s_axis_b_tvalid(sum_valid[h*2+1] && sum_last[h*2+1]),.s_axis_b_tdata(sum[h*2+1]),.m_axis_result_tvalid(pair_valid[h]),.m_axis_result_tdata(pair_data[h]));
 end endgenerate
 fp32add11 final_add(.aclk(clk),.s_axis_a_tvalid(pair_valid[0]),.s_axis_a_tdata(pair_data[0]),
  .s_axis_b_tvalid(pair_valid[1]),.s_axis_b_tdata(pair_data[1]),.m_axis_result_tvalid(result_valid),.m_axis_result_tdata(result_data));
 integer lane;
 always_ff @(posedge clk)begin
  for(lane=0;lane<4;lane=lane+1)if(vector_valid && vector_ready && vector_index[1:0]==2'(lane))vector_mem[vector_index[11:2]][lane*32+:32]<=vector_data;
  vector_read<=vector_mem[column];weight_delay<=weight_data;
  if(reset)begin busy<=0;receiving<=0;drain<=96;column<=0;last_column<=0;row<=0;last_row<=0;result_row<=0;valid_delay<=0;last_delay<=0;last_mul<=0;credits<=0;count<=0;wr<=0;rd<=0;done<=0;end
  else begin
   done<=0;if(drain!=0)drain<=drain-1'b1;
   valid_delay<=accept;last_delay<=accept && column==last_column;last_mul<={last_mul[6:0],last_delay};
   case({accept && column==0,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(start && start_ready)begin busy<=1;receiving<=1;column<=0;row<=0;result_row<=0;last_column<=columns_minus_one;last_row<=rows_minus_one;end
   if(accept)begin
    if(column==last_column)begin column<=0;if(row==last_row)receiving<=0;else row<=row+1'b1;end
    else column<=column+1'b1;
   end
   if(push)begin fifo[wr]<={result_row,result_data};result_row<=result_row+1'b1;wr<=wr+1'b1;end
   if(pop)begin rd<=rd+1'b1;if(out_index==last_row)begin busy<=0;done<=1;end end
  end
 end
endmodule
