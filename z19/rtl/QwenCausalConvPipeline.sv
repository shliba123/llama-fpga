`timescale 1ns/1ps
// Four-tap FP32 causal convolution, two cycles/channel with synchronous BRAM.
// Preactivation output; apply QwenActivationFp32(SiLU) next.
module QwenCausalConvPipeline #(parameter C=6144,parameter CW=$clog2(C),parameter WW=$clog2(C*4))(
 input logic clk,reset,
 input logic weight_valid,output logic weight_ready,input logic [WW-1:0] weight_index,input logic [31:0] weight_data,
 input logic context_write_valid,output logic context_write_ready,
 input logic [CW-1:0] context_write_index,input logic [127:0] context_write_data,
 input logic [CW-1:0] context_read_index,output logic [127:0] context_read_data,
 input logic start,output logic start_ready,input logic clear_state,
 input logic input_valid,output logic input_ready,input logic [31:0] input_data,
 output logic out_valid,input logic out_ready,output logic [CW-1:0] out_index,output logic [31:0] out_data,output logic done
);
 localparam IDLE=0,PREFETCH=1,INPUT=2,DRAIN=3;
 logic [1:0] phase;logic clear_frame;
 logic [CW-1:0] channel;
 (* ram_style="block" *)logic [127:0] weights[0:C-1],history[0:C-1];
 logic [127:0] read_weights,read_history;
 logic [6:0] reset_drain,credits,count;
 logic [5:0] wr,rd;
 logic [31:0] fifo_data[0:63];logic [CW-1:0] fifo_index[0:63];
 logic [CW-1:0] tags[0:29];
 wire accept=input_valid && input_ready;
 wire [127:0] window=clear_frame ? {input_data,96'd0} : {input_data,read_history[127:32]};
 wire [3:0] mul_valid;wire [31:0] mul_data[0:3];
 wire [1:0] add_valid;wire [31:0] add_data[0:1];
 wire result_valid;wire [31:0] result_data;
 wire pop=out_valid && out_ready;
 wire push=result_valid && reset_drain==0 && !reset;
 wire context_write=context_write_valid && context_write_ready;
 wire [CW-1:0] history_write_index=context_write ? context_write_index : channel;
 wire [127:0] history_write_data=context_write ? context_write_data : window;
 assign context_write_ready=phase==IDLE && !start && !weight_valid;
 assign context_read_data=read_history;
 assign start_ready=phase==IDLE && reset_drain==0 && !context_write_valid;
 assign weight_ready=phase==IDLE && !start;
 assign input_ready=phase==INPUT && credits<64;
 assign out_valid=count!=0 && !reset;assign out_data=fifo_data[rd];assign out_index=fifo_index[rd];
 genvar lane;
 generate for(lane=0;lane<4;lane=lane+1)begin : products
  fp32mul8 mul(.aclk(clk),.s_axis_a_tvalid(accept),.s_axis_a_tdata(window[lane*32+:32]),
   .s_axis_b_tvalid(accept),.s_axis_b_tdata(read_weights[lane*32+:32]),.m_axis_result_tvalid(mul_valid[lane]),.m_axis_result_tdata(mul_data[lane]));
 end
 for(lane=0;lane<2;lane=lane+1)begin : pairs
  fp32add11 add(.aclk(clk),.s_axis_a_tvalid(mul_valid[lane*2]),.s_axis_a_tdata(mul_data[lane*2]),
   .s_axis_b_tvalid(mul_valid[lane*2+1]),.s_axis_b_tdata(mul_data[lane*2+1]),.m_axis_result_tvalid(add_valid[lane]),.m_axis_result_tdata(add_data[lane]));
 end endgenerate
 fp32add11 final_add(.aclk(clk),.s_axis_a_tvalid(add_valid[0]),.s_axis_a_tdata(add_data[0]),
  .s_axis_b_tvalid(add_valid[1]),.s_axis_b_tdata(add_data[1]),.m_axis_result_tvalid(result_valid),.m_axis_result_tdata(result_data));
 integer bank,j;
 always_ff @(posedge clk)begin
  for(bank=0;bank<4;bank=bank+1)if(weight_valid && weight_ready && weight_index[1:0]==2'(bank))
   weights[weight_index[WW-1:2]][bank*32+:32]<=weight_data;
  if(accept || context_write)history[history_write_index]<=history_write_data;
  read_weights<=weights[channel];read_history<=history[phase==IDLE ? context_read_index : channel];
  tags[0]<=channel;for(j=1;j<30;j=j+1)tags[j]<=tags[j-1];
  if(reset)begin phase<=IDLE;channel<=0;clear_frame<=0;reset_drain<=64;credits<=0;count<=0;wr<=0;rd<=0;done<=0;end
  else begin
   done<=0;
   if(reset_drain!=0)begin reset_drain<=reset_drain-1'b1;credits<=0;count<=0;wr<=0;rd<=0;end
   else begin
    case({accept,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
    case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
    if(push)begin fifo_data[wr]<=result_data;fifo_index[wr]<=tags[29];wr<=wr+1'b1;end
    if(pop)begin rd<=rd+1'b1;if(out_index==CW'(C-1))begin phase<=IDLE;done<=1;end end
   end
   case(phase)
    IDLE:if(start && start_ready)begin channel<=0;clear_frame<=clear_state;phase<=PREFETCH;end
    PREFETCH:phase<=INPUT;
    INPUT:if(accept)begin if(channel==CW'(C-1))phase<=DRAIN;else begin channel<=channel+1'b1;phase<=PREFETCH;end end
    default:begin end
   endcase
  end
 end
endmodule
