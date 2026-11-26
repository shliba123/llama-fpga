`timescale 1ns/1ps
// Full GQA attention plus sigmoid output gate, before the shared o_proj GEMV.
// Input Q/K are normalized+rotated; load projected gate[head][dimension] first.
// Scalar outputs use head-major indices, arriving dimension-major.
module QwenFullAttentionGated4 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic [CONTEXT_BITS-1:0] tokens_minus_one,
 input logic query_valid,output logic query_ready,input logic [1:0] query_head,
 input logic [7:0] query_index,input logic [31:0] query_data,
 input logic gate_valid,output logic gate_ready,input logic [9:0] gate_index,input logic [31:0] gate_data,
 input logic key_valid,output logic key_ready,input logic [31:0] key_data,
 input logic value_valid,output logic value_ready,input logic [31:0] value_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [9:0] out_index,output logic done
);
 logic active;logic [1:0] lane;logic sending;
 (* ram_style="block" *)logic [31:0] gates[0:1023];logic [31:0] gate_read;
 wire raw_start_ready,raw_query_ready,raw_valid,raw_done,gate_input_ready;
 wire [127:0] raw_data;wire [7:0] raw_index;
 wire gate_accept=sending && gate_input_ready;
 assign start_ready=!active && raw_start_ready && !reset;
 assign query_ready=!active && raw_query_ready && !reset;
 assign gate_ready=!active && !reset;
 QwenFullAttentionCore4 #(.CONTEXT_BITS(CONTEXT_BITS)) core(.clk(clk),.reset(reset),.start(start && start_ready),.start_ready(raw_start_ready),.tokens_minus_one(tokens_minus_one),
  .query_valid(query_valid && !active),.query_ready(raw_query_ready),.query_head(query_head),.query_index(query_index),.query_data(query_data),
  .key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),.value_valid(value_valid),.value_ready(value_ready),.value_data(value_data),
  .out_valid(raw_valid),.out_ready(gate_accept && lane==3),.out_data(raw_data),.out_index(raw_index),.done(raw_done));
 QwenSigmoidGateFp32 gate_unit(.clk(clk),.reset(reset),.in_valid(sending),.in_ready(gate_input_ready),
  .in_data(raw_data[lane*32+:32]),.in_gate(gate_read),.in_index({lane,raw_index}),
  .out_valid(out_valid),.out_ready(out_ready),.out_data(out_data),.out_index(out_index));
 always_ff @(posedge clk)begin
  if(gate_valid && gate_ready)gates[gate_index]<=gate_data;
  if(raw_valid && !sending)gate_read<=gates[{lane,raw_index}];
  if(reset)begin active<=0;lane<=0;sending<=0;done<=0;end
  else begin
   done<=0;
   if(start && start_ready)begin active<=1;lane<=0;end
   if(raw_valid && !sending)sending<=1;
   if(gate_accept)begin sending<=0;lane<=lane+1'b1;end
   if(out_valid && out_ready && out_index==1023)begin active<=0;done<=1;end
  end
 end
endmodule
