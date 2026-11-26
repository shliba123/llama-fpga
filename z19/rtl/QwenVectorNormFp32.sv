`timescale 1ns/1ps
// FP32 vector normalization, length 1..1024. gamma is EFFECTIVE multiplier:
// ordinary Qwen3.5 RMSNorm needs (1+checkpoint_weight), gated norm uses weight.
// variance_scale=1/N for RMS, 1 for L2. post_scale folds an optional Q scale.
module QwenVectorNormFp32 (
 input logic clk,reset,
 input logic start,output logic start_ready,input logic [9:0] length_minus_one,
 input logic [31:0] variance_scale,epsilon,post_scale,
 input logic input_valid,output logic input_ready,input logic [31:0] input_data,input_gamma,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,
 output logic [31:0] out_data,output logic done
);
`ifdef QWEN_FAST_NORM
 QwenVectorNormFp32Fast fast(.*);
`else
 localparam IDLE=0,LOAD=1,SUM_WAIT=2,SCALE_REQ=3,SCALE_WAIT=4,EPS_REQ=5,EPS_WAIT=6,
 RSQRT_REQ=7,RSQRT_WAIT=8,POST_REQ=9,POST_WAIT=10,READ=11,X_REQ=12,X_WAIT=13,G_REQ=14,G_WAIT=15,OUTPUT=16;
 logic [4:0] phase;
 logic [6:0] drain;
 logic [9:0] last,position;
 logic [31:0] scale_reg,eps_reg,post_reg,temporary,factor,answer;
 (* ram_style="block" *)logic [63:0] vectors[0:1023];
 logic [63:0] vector_read;
 wire accepted=input_valid && input_ready;
 logic [7:0] last_delay;
 wire square_valid,sum_valid,sum_last,root_valid;
 wire [31:0] square_data,sum_data,root_data;
 wire alu_ready,alu_result_valid;logic alu_valid,alu_result_ready;
 logic [1:0] alu_op;logic [31:0] alu_a,alu_b;wire [31:0] alu_result_data;
 assign start_ready=phase==IDLE && drain==0;
 assign input_ready=phase==LOAD;
 assign out_valid=phase==OUTPUT;assign out_index=position;assign out_data=answer;
 fp32mul8 square(.aclk(clk),.s_axis_a_tvalid(accepted),.s_axis_a_tdata(input_data),
  .s_axis_b_tvalid(accepted),.s_axis_b_tdata(input_data),.m_axis_result_tvalid(square_valid),.m_axis_result_tdata(square_data));
 qwen_fp32norm_acc sum(.aclk(clk),.aresetn(!reset),.s_axis_a_tvalid(square_valid && (phase==LOAD || phase==SUM_WAIT)),
  .s_axis_a_tdata(square_data),.s_axis_a_tlast(last_delay[7]),.m_axis_result_tvalid(sum_valid),
  .m_axis_result_tdata(sum_data),.m_axis_result_tlast(sum_last));
 fp32rsqrt32 root(.aclk(clk),.s_axis_a_tvalid(phase==RSQRT_REQ),.s_axis_a_tdata(temporary),
  .m_axis_result_tvalid(root_valid),.m_axis_result_tdata(root_data));
 QwenFp32Alu alu(.clk(clk),.reset(reset),.req_valid(alu_valid),.req_ready(alu_ready),
  .req_op(alu_op),.req_a(alu_a),.req_b(alu_b),.result_valid(alu_result_valid),
  .result_ready(alu_result_ready),.result_data(alu_result_data));
 always_comb begin
  alu_valid=0;alu_op=0;alu_a=temporary;alu_b=0;alu_result_ready=0;
  case(phase)
   SCALE_REQ:begin alu_valid=1;alu_b=scale_reg;end
   EPS_REQ:begin alu_valid=1;alu_op=1;alu_b=eps_reg;end
   POST_REQ:begin alu_valid=1;alu_b=post_reg;end
   X_REQ:begin alu_valid=1;alu_a=vector_read[31:0];alu_b=factor;end
   G_REQ:begin alu_valid=1;alu_b=vector_read[63:32];end
   SCALE_WAIT,EPS_WAIT,POST_WAIT,X_WAIT,G_WAIT:alu_result_ready=1;
   default:begin end
  endcase
 end
 always_ff @(posedge clk)begin
  if(accepted)vectors[position]<={input_gamma,input_data};
  vector_read<=vectors[position];
  if(reset)begin phase<=IDLE;drain<=64;last<=0;position<=0;scale_reg<=0;eps_reg<=0;post_reg<=0;temporary<=0;factor<=0;answer<=0;done<=0;last_delay<=0;end
  else begin
   done<=0;if(drain!=0)drain<=drain-1'b1;
   last_delay<={last_delay[6:0],accepted && position==last};
   case(phase)
    IDLE:if(start && start_ready)begin last<=length_minus_one;position<=0;scale_reg<=variance_scale;eps_reg<=epsilon;post_reg<=post_scale;phase<=LOAD;end
    LOAD:if(accepted)begin if(position==last)phase<=SUM_WAIT;else position<=position+1'b1;end
    SUM_WAIT:if(sum_valid && sum_last)begin temporary<=sum_data;phase<=SCALE_REQ;end
    SCALE_REQ,EPS_REQ,POST_REQ,X_REQ,G_REQ:if(alu_ready)phase<=phase+1'b1;
    SCALE_WAIT:if(alu_result_valid)begin temporary<=alu_result_data;phase<=EPS_REQ;end
    EPS_WAIT:if(alu_result_valid)begin temporary<=alu_result_data;phase<=RSQRT_REQ;end
    RSQRT_REQ:phase<=RSQRT_WAIT;
    RSQRT_WAIT:if(root_valid)begin temporary<=root_data;phase<=POST_REQ;end
    POST_WAIT:if(alu_result_valid)begin factor<=alu_result_data;position<=0;phase<=READ;end
    READ:phase<=X_REQ;
    X_WAIT:if(alu_result_valid)begin temporary<=alu_result_data;phase<=G_REQ;end
    G_WAIT:if(alu_result_valid)begin answer<=alu_result_data;phase<=OUTPUT;end
    OUTPUT:if(out_ready)begin if(position==last)begin done<=1;phase<=IDLE;end else begin position<=position+1'b1;phase<=READ;end end
    default:begin end
   endcase
  end
 end
`endif
endmodule
