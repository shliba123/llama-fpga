`timescale 1ns/1ps
// Streaming x*sigmoid(gate), paired through a64-entry operand FIFO.
// Product credits include all multiplier operations in flight.
module QwenSigmoidGateFp32 #(parameter TAG_W=10,parameter SILU=0)(
 input logic clk,reset,input logic in_valid,output logic in_ready,
 input logic [31:0] in_data,in_gate,input logic [TAG_W-1:0] in_index,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [TAG_W-1:0] out_index
);
 logic [TAG_W+31:0] operands[0:63];logic [5:0] ow,orr;
 wire act_ready,act_valid;wire [31:0] act_data;
 logic [4:0] credits,count;logic [3:0] wr,rd;
 logic [TAG_W+31:0] results[0:15];logic [TAG_W-1:0] tags[0:7];
 logic [3:0] drain;
 wire accept=in_valid && in_ready;
 wire issue=act_valid && credits<16 && drain==0 && !reset;
 wire product_valid;wire [31:0] product_data;
 wire pop=out_valid && out_ready;
 wire push=product_valid && drain==0 && !reset;
 assign in_ready=act_ready && drain==0 && !reset;
 assign out_valid=count!=0 && !reset;assign out_data=results[rd][31:0];assign out_index=results[rd][TAG_W+31:32];
 QwenActivationFp32 activation(.clk(clk),.reset(reset),.input_valid(in_valid && drain==0),.input_ready(act_ready),
  .sigmoid(SILU==0),.input_data(in_gate),.out_valid(act_valid),.out_ready(credits<16 && drain==0),.out_data(act_data));
 fp32mul8 multiplier(.aclk(clk),.s_axis_a_tvalid(issue),.s_axis_a_tdata(operands[orr][31:0]),
  .s_axis_b_tvalid(issue),.s_axis_b_tdata(act_data),.m_axis_result_tvalid(product_valid),.m_axis_result_tdata(product_data));
 integer i;
 always_ff @(posedge clk)begin
  tags[0]<=operands[orr][TAG_W+31:32];for(i=1;i<8;i=i+1)tags[i]<=tags[i-1];
  if(reset)begin ow<=0;orr<=0;credits<=0;count<=0;wr<=0;rd<=0;drain<=12;end
  else if(drain!=0)begin drain<=drain-1'b1;end
  else begin
   if(accept)begin operands[ow]<={in_index,in_data};ow<=ow+1'b1;end
   if(issue)orr<=orr+1'b1;
   case({issue,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(push)begin results[wr]<={tags[7],product_data};wr<=wr+1'b1;end
   if(pop)rd<=rd+1'b1;
  end
 end
endmodule
