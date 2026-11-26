`timescale 1ns/1ps
// Stable, buffered softmax for finite FP32 scores. Subtract max before exp;
// use the full-range accumulator so small probabilities survive summation.
module QwenSoftmaxFp32 #(parameter AW=11)(
 input logic clk,reset,start,input logic [AW-1:0] length_minus_one,
 input logic in_valid,output logic in_ready,input logic [31:0] in_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [AW-1:0] out_index,output logic busy,done
);
 typedef enum logic [3:0] {IDLE,LOAD,READ_SCORE,SUBMIT,SUB_WAIT,EXP_WAIT,
 SUM_WAIT,DIV_WAIT,READ_EXP,MUL_SUBMIT,MUL_WAIT,OUTPUT} phase_t;
 phase_t phase;
 (* ram_style="block" *) logic [31:0] memory[0:(1<<AW)-1];
 logic [31:0] read_data,maximum,reciprocal;
 logic [AW-1:0] index,last;
 logic [6:0] drain;
 wire alu_ready,alu_valid;wire [31:0] alu_data;
 wire exp_valid;wire [31:0] exp_data;
 wire sum_valid,sum_last;wire [31:0] sum_data;
 wire div_valid;wire [31:0] div_data;
 wire alu_request=phase==SUBMIT || phase==MUL_SUBMIT;
 function automatic greater(input logic [31:0] a,b);
  if(a[31]!=b[31]) greater=!a[31];
  else if(a[31]) greater=a[30:0]<b[30:0];
  else greater=a[30:0]>b[30:0];
 endfunction
 assign busy=phase!=IDLE || drain!=0;
 assign in_ready=phase==LOAD;
 assign out_valid=phase==OUTPUT;
 assign out_index=index;
 QwenFp32Alu alu(.clk(clk),.reset(reset),.req_valid(alu_request),.req_ready(alu_ready),
  .req_op(phase==SUBMIT ? 2'd2 : 2'd0),.req_a(read_data),
  .req_b(phase==SUBMIT ? maximum : reciprocal),.result_valid(alu_valid),
  .result_ready(1'b1),.result_data(alu_data));
 fp32exp20 exponential(.aclk(clk),.s_axis_a_tvalid(phase==SUB_WAIT && alu_valid),
  .s_axis_a_tdata(alu_data),.m_axis_result_tvalid(exp_valid),.m_axis_result_tdata(exp_data));
 qwen_fp32norm_acc accumulator(.aclk(clk),.aresetn(!reset),
  .s_axis_a_tvalid(phase==EXP_WAIT && exp_valid),.s_axis_a_tlast(index==last),
  .s_axis_a_tdata(exp_data),.m_axis_result_tvalid(sum_valid),
  .m_axis_result_tlast(sum_last),.m_axis_result_tdata(sum_data));
 fp32div28 divider(.aclk(clk),.s_axis_a_tvalid(phase==SUM_WAIT && sum_valid && sum_last),
  .s_axis_a_tdata(32'h3f800000),.s_axis_b_tvalid(phase==SUM_WAIT && sum_valid && sum_last),
  .s_axis_b_tdata(sum_data),.m_axis_result_tvalid(div_valid),.m_axis_result_tdata(div_data));
 always_ff @(posedge clk)begin
  if(phase==READ_SCORE || phase==READ_EXP)read_data<=memory[index];
  if(!reset && phase==LOAD && in_valid)memory[index]<=in_data;
  if(!reset && phase==EXP_WAIT && exp_valid)memory[index]<=exp_data;
  if(reset)begin phase<=IDLE;drain<=64;index<=0;last<=0;maximum<=32'hff800000;reciprocal<=0;out_data<=0;done<=0;end
  else begin
   done<=0;
   if(drain!=0)drain<=drain-1'b1;
   else case(phase)
    IDLE:if(start)begin last<=length_minus_one;index<=0;maximum<=32'hff800000;phase<=LOAD;end
    LOAD:if(in_valid)begin
     if(greater(in_data,maximum))maximum<=in_data;
     if(index==last)begin index<=0;phase<=READ_SCORE;end else index<=index+1'b1;
    end
    READ_SCORE:phase<=SUBMIT;
    SUBMIT:if(alu_ready)phase<=SUB_WAIT;
    SUB_WAIT:if(alu_valid)phase<=EXP_WAIT;
    EXP_WAIT:if(exp_valid)begin
     if(index==last)phase<=SUM_WAIT;
     else begin index<=index+1'b1;phase<=READ_SCORE;end
    end
    SUM_WAIT:if(sum_valid && sum_last)phase<=DIV_WAIT;
    DIV_WAIT:if(div_valid)begin reciprocal<=div_data;index<=0;phase<=READ_EXP;end
    READ_EXP:phase<=MUL_SUBMIT;
    MUL_SUBMIT:if(alu_ready)phase<=MUL_WAIT;
    MUL_WAIT:if(alu_valid)begin out_data<=alu_data;phase<=OUTPUT;end
    OUTPUT:if(out_ready)begin
     if(index==last)begin phase<=IDLE;done<=1;end
     else begin index<=index+1'b1;phase<=READ_EXP;end
    end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
