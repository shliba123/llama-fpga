`timescale 1ns/1ps
// Ready/valid adapter for the existing nonblocking fp32mul8/fp32add11 IPs.
// Reset cannot reset those IPs, so drain for longer than their maximum latency.
module QwenFp32Alu (
 input logic clk, reset,
 input logic req_valid, output logic req_ready,
 input logic [1:0] req_op, input logic [31:0] req_a, req_b,
 output logic result_valid, input logic result_ready, output logic [31:0] result_data
);
 logic busy, select_mul;
 logic [3:0] drain;
 wire accept=req_valid && req_ready;
 wire mul_valid=accept && req_op==0;
 wire add_valid=accept && req_op!=0;
 wire [31:0] add_b=req_op==2 ? (req_b ^ 32'h80000000) : req_b;
 wire mul_done, add_done;
 wire [31:0] mul_result, add_result;
 assign req_ready=!reset && drain==0 && !busy && !result_valid;
 fp32mul8 multiplier(.aclk(clk),.s_axis_a_tvalid(mul_valid),.s_axis_a_tdata(req_a),
   .s_axis_b_tvalid(mul_valid),.s_axis_b_tdata(req_b),
   .m_axis_result_tvalid(mul_done),.m_axis_result_tdata(mul_result));
 fp32add11 adder(.aclk(clk),.s_axis_a_tvalid(add_valid),.s_axis_a_tdata(req_a),
   .s_axis_b_tvalid(add_valid),.s_axis_b_tdata(add_b),
   .m_axis_result_tvalid(add_done),.m_axis_result_tdata(add_result));
 always_ff @(posedge clk) begin
   if(reset) begin busy<=0; select_mul<=0; drain<=12; result_valid<=0; result_data<=0; end
   else if(drain!=0) begin drain<=drain-1'b1; busy<=0; result_valid<=0; end
   else begin
     if(result_valid && result_ready) result_valid<=0;
     if(accept) begin busy<=1; select_mul<=req_op==0; end
     if(busy && (select_mul ? mul_done : add_done)) begin
       result_data<=select_mul ? mul_result : add_result;
       result_valid<=1; busy<=0;
     end
   end
 end
endmodule
