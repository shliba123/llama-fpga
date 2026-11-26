`timescale 1ns/1ps
// Depthwise causal K=4 convolution, FP32 preactivation only (SiLU follows).
// Single outstanding external ALU request; op 0 multiply, 1 add.
// Weights are [channel,oldest..newest]. State persists across token frames.
module QwenCausalConv #(parameter C=6144, parameter CW=$clog2(C), parameter WW=$clog2(C*4)) (
 input logic clk, reset,
 input logic weight_valid, output logic weight_ready,
 input logic [WW-1:0] weight_index, input logic [31:0] weight_data,
 input logic start, output logic start_ready, input logic clear_state,
 input logic input_valid, output logic input_ready, input logic [31:0] input_data,
 output logic alu_valid, input logic alu_ready, output logic [1:0] alu_op,
 output logic [31:0] alu_a, alu_b,
 input logic result_valid, output logic result_ready, input logic [31:0] result_data,
 output logic out_valid, input logic out_ready,
 output logic [CW-1:0] out_index, output logic [31:0] out_data, output logic done
);
 localparam IDLE=0, INPUT=1, MUL_REQ=2, MUL_WAIT=3, ADD_REQ=4, ADD_WAIT=5, OUTPUT=6;
 logic [2:0] phase;
 logic [31:0] weights [0:C*4-1], history [0:C*4-1];
 logic [CW-1:0] channel;
 logic [1:0] tap;
 logic clear_frame;
 logic [31:0] acc, product;
 wire [WW-1:0] base = WW'(channel)*WW'(4);
 wire [WW-1:0] addr = base + WW'(tap);
 assign weight_ready=phase==IDLE && !start;
 assign start_ready=phase==IDLE;
 assign input_ready=phase==INPUT;
 assign out_valid=phase==OUTPUT;
 assign out_index=channel;
 assign out_data=acc;
 assign alu_valid=phase==MUL_REQ || phase==ADD_REQ;
 assign alu_op=phase==ADD_REQ ? 2'd1 : 2'd0;
 assign alu_a=phase==ADD_REQ ? acc : history[addr];
 assign alu_b=phase==ADD_REQ ? product : weights[addr];
 assign result_ready=phase==MUL_WAIT || phase==ADD_WAIT;
 always_ff @(posedge clk) begin
  if(reset) begin phase<=IDLE; channel<=0; tap<=0; clear_frame<=0; acc<=0; product<=0; done<=0; end
  else begin
   done<=0;
   if(weight_valid && weight_ready) weights[weight_index]<=weight_data;
   case(phase)
    IDLE: if(start) begin clear_frame<=clear_state; channel<=0; phase<=INPUT; end
    INPUT: if(input_valid) begin
      history[base]<=clear_frame ? 32'd0 : history[base+1];
      history[base+1]<=clear_frame ? 32'd0 : history[base+2];
      history[base+2]<=clear_frame ? 32'd0 : history[base+3];
      history[base+3]<=input_data;
      acc<=0; tap<=0; phase<=MUL_REQ;
    end
    MUL_REQ: if(alu_ready) phase<=MUL_WAIT;
    MUL_WAIT: if(result_valid) begin product<=result_data; phase<=ADD_REQ; end
    ADD_REQ: if(alu_ready) phase<=ADD_WAIT;
    ADD_WAIT: if(result_valid) begin
      acc<=result_data;
      if(tap==3) phase<=OUTPUT;
      else begin tap<=tap+1'b1; phase<=MUL_REQ; end
    end
    OUTPUT: if(out_ready) begin
      if(channel==CW'(C-1)) begin done<=1; phase<=IDLE; end
      else begin channel<=channel+1'b1; phase<=INPUT; end
    end
    default: begin end
   endcase
  end
 end
endmodule
