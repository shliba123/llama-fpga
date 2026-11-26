`timescale 1ns/1ps
// Q/K head preparation: RMSNorm256 (effective gamma=1+weight), partial RoPE64.
// Load cosine/sine before start. Consume256 projected elements with gamma.
module QwenQkPrepareFp32(
 input logic clk,reset,start,output logic start_ready,
 input logic coeff_valid,output logic coeff_ready,input logic coeff_sine,
 input logic [5:0] coeff_index,input logic [31:0] coeff_data,
 input logic in_valid,output logic in_ready,input logic [31:0] in_data,in_gamma,
 output logic out_valid,input logic out_ready,output logic [7:0] out_index,
 output logic [31:0] out_data,output logic done
);
 typedef enum logic [1:0] {IDLE,NORM,ROPE_START,ROPE} phase_t;phase_t phase;
 wire norm_ready,norm_valid,norm_done;wire [9:0] norm_index;wire [31:0] norm_data;
 wire rope_ready,rope_load_ready,rope_done;
 assign start_ready=phase==IDLE && norm_ready && rope_ready && !reset;
 assign coeff_ready=phase==IDLE && rope_load_ready && !reset;
 QwenVectorNormFp32 norm(.clk(clk),.reset(reset),.start(start && start_ready),.start_ready(norm_ready),
  .length_minus_one(10'd255),.variance_scale(32'h3b800000),.epsilon(32'h358637bd),.post_scale(32'h3f800000),
  .input_valid(in_valid),.input_ready(in_ready),.input_data(in_data),.input_gamma(in_gamma),
  .out_valid(norm_valid),.out_ready(rope_load_ready),.out_index(norm_index),.out_data(norm_data),.done(norm_done));
 QwenPartialRoPEFp32 rope(.clk(clk),.reset(reset),.load_valid(phase==IDLE ? coeff_valid : norm_valid),.load_ready(rope_load_ready),
  .load_kind(phase==IDLE ? (coeff_sine ? 2'd2 : 2'd1) : 2'd0),.load_index(phase==IDLE ? {2'd0,coeff_index} : norm_index[7:0]),
  .load_data(phase==IDLE ? coeff_data : norm_data),.start(phase==ROPE_START),.start_ready(rope_ready),
  .out_valid(out_valid),.out_ready(out_ready),.out_index(out_index),.out_data(out_data),.done(rope_done));
 always_ff @(posedge clk)begin
  if(reset)begin phase<=IDLE;done<=0;end
  else begin done<=0;case(phase)
   IDLE:if(start && start_ready)phase<=NORM;
   NORM:if(norm_done)phase<=ROPE_START;
   ROPE_START:if(rope_ready)phase<=ROPE;
   ROPE:if(rope_done)begin phase<=IDLE;done<=1;end
  endcase end
 end
endmodule
