`timescale 1ns/1ps
module QwenDeltaHeadFp32 (
 input logic clk,reset,
 input logic load_valid,output logic load_ready,input logic [1:0] load_kind,
 input logic [13:0] load_index,input logic [31:0] load_data,
 input logic [13:0] state_read_index,output logic [31:0] state_read_data,
 input logic start,output logic start_ready,input logic clear_state,
 input logic [31:0] decay,beta,
 output logic out_valid,input logic out_ready,output logic [6:0] out_index,
 output logic [31:0] out_data,output logic done
);
 wire alu_valid,alu_ready,result_valid,result_ready;
 wire [1:0] alu_op;wire [31:0] alu_a,alu_b,result_data;
 QwenDeltaHead head(.*);
 QwenFp32Alu alu(.clk(clk),.reset(reset),.req_valid(alu_valid),.req_ready(alu_ready),
  .req_op(alu_op),.req_a(alu_a),.req_b(alu_b),.result_valid(result_valid),
  .result_ready(result_ready),.result_data(result_data));
endmodule
