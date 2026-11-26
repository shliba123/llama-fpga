`timescale 1ns/1ps
// FP32 vector normalization, length 1..1024. gamma is EFFECTIVE multiplier:
// ordinary Qwen3.5 RMSNorm needs (1+checkpoint_weight), gated norm uses weight.
// variance_scale=1/N for RMS, 1 for L2. post_scale folds an optional Q scale.
module QwenVectorNormFp32Fast (
 input logic clk,reset,
 input logic start,output logic start_ready,input logic [9:0] length_minus_one,
 input logic [31:0] variance_scale,epsilon,post_scale,
 input logic input_valid,output logic input_ready,input logic [31:0] input_data,input_gamma,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,
 output logic [31:0] out_data,output logic done
);
 localparam IDLE=0,LOAD=1,SUM_WAIT=2,SCALE_REQ=3,SCALE_WAIT=4,EPS_REQ=5,EPS_WAIT=6,
 RSQRT_REQ=7,RSQRT_WAIT=8,POST_REQ=9,POST_WAIT=10,STREAM=11,OUTPUT_DRAIN=12;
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
 assign out_valid=count!=0 && !reset;assign out_index=fifo_index[rd];assign out_data=fifo_data[rd];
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
 logic [5:0] credits,count;
 logic [4:0] wr,rd;
 logic [31:0] fifo_data[0:31];logic [9:0] fifo_index[0:31];
 logic seed;logic [9:0] seed_index,x_tag[0:7],g_tag[0:7];logic [31:0] gamma_delay[0:7];
 wire issue=phase==STREAM && credits<32 && !reset;
 wire pop=out_valid && out_ready;
 wire x_valid,g_valid;wire [31:0] x_data,g_data;
 wire push=g_valid && (phase==STREAM || phase==OUTPUT_DRAIN) && !reset;
 fp32mul8 normalize_x(.aclk(clk),.s_axis_a_tvalid(seed),.s_axis_a_tdata(vector_read[31:0]),
  .s_axis_b_tvalid(seed),.s_axis_b_tdata(factor),.m_axis_result_tvalid(x_valid),.m_axis_result_tdata(x_data));
 fp32mul8 normalize_gamma(.aclk(clk),.s_axis_a_tvalid(x_valid),.s_axis_a_tdata(x_data),
  .s_axis_b_tvalid(x_valid),.s_axis_b_tdata(gamma_delay[7]),.m_axis_result_tvalid(g_valid),.m_axis_result_tdata(g_data));
 integer j;
 always_ff @(posedge clk)begin
  gamma_delay[0]<=vector_read[63:32];x_tag[0]<=seed_index;g_tag[0]<=x_tag[7];
  for(j=1;j<8;j=j+1)begin gamma_delay[j]<=gamma_delay[j-1];x_tag[j]<=x_tag[j-1];g_tag[j]<=g_tag[j-1];end
 end
 always_comb begin
  alu_valid=0;alu_op=0;alu_a=temporary;alu_b=0;alu_result_ready=0;
  case(phase)
   SCALE_REQ:begin alu_valid=1;alu_b=scale_reg;end
   EPS_REQ:begin alu_valid=1;alu_op=1;alu_b=eps_reg;end
   POST_REQ:begin alu_valid=1;alu_b=post_reg;end
   SCALE_WAIT,EPS_WAIT,POST_WAIT:alu_result_ready=1;
   default:begin end
  endcase
 end
 always_ff @(posedge clk)begin
  if(accepted)vectors[position]<={input_gamma,input_data};
  vector_read<=vectors[position];
  if(reset)begin phase<=IDLE;drain<=64;last<=0;position<=0;scale_reg<=0;eps_reg<=0;post_reg<=0;temporary<=0;factor<=0;answer<=0;done<=0;last_delay<=0;seed<=0;seed_index<=0;credits<=0;count<=0;wr<=0;rd<=0;end
  else begin
   seed<=issue;seed_index<=position;
   case({issue,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(push)begin fifo_data[wr]<=g_data;fifo_index[wr]<=g_tag[7];wr<=wr+1'b1;end
   if(pop)rd<=rd+1'b1;
   done<=0;if(drain!=0)drain<=drain-1'b1;
   last_delay<={last_delay[6:0],accepted && position==last};
   case(phase)
    IDLE:if(start && start_ready)begin last<=length_minus_one;position<=0;scale_reg<=variance_scale;eps_reg<=epsilon;post_reg<=post_scale;phase<=LOAD;end
    LOAD:if(accepted)begin if(position==last)phase<=SUM_WAIT;else position<=position+1'b1;end
    SUM_WAIT:if(sum_valid && sum_last)begin temporary<=sum_data;phase<=SCALE_REQ;end
    SCALE_REQ,EPS_REQ,POST_REQ:if(alu_ready)phase<=phase+1'b1;
    SCALE_WAIT:if(alu_result_valid)begin temporary<=alu_result_data;phase<=EPS_REQ;end
    EPS_WAIT:if(alu_result_valid)begin temporary<=alu_result_data;phase<=RSQRT_REQ;end
    RSQRT_REQ:phase<=RSQRT_WAIT;
    RSQRT_WAIT:if(root_valid)begin temporary<=root_data;phase<=POST_REQ;end
    POST_WAIT:if(alu_result_valid)begin factor<=alu_result_data;position<=0;phase<=STREAM;end
    STREAM:if(issue)begin if(position==last)phase<=OUTPUT_DRAIN;else position<=position+1'b1;end
    OUTPUT_DRAIN:if(pop && out_index==last)begin done<=1;phase<=IDLE;end
    default:begin end
   endcase
  end
 end
endmodule
