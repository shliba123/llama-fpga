`timescale 1ns/1ps
// Per-head delta gates: beta=sigmoid(b), decay=exp(negative_exp_A*softplus(a+dt)).
// negative_exp_A is precomputed FP32 -exp(A_log), not the raw checkpoint value.
// For x<-4 use exp(x)*(1-exp(x)/2+exp(x)^2/3), avoiding log(1+y) cancellation.
// Cubic branch error at the boundary is <3e-8 absolute in softplus.
module QwenDecayGateFp32 (
 input logic clk,reset,input logic start,output logic start_ready,
 input logic [31:0] a,b,dt_bias,negative_exp_A,
 output logic out_valid,input logic out_ready,output logic [31:0] decay,beta
);
 localparam IDLE=0,X_REQ=1,X_WAIT=2,EX_REQ=3,EX_WAIT=4,
 P1_REQ=5,P1_WAIT=6,P2_REQ=7,P2_WAIT=8,P3_REQ=9,P3_WAIT=10,
 P4_REQ=11,P4_WAIT=12,P5_REQ=13,P5_WAIT=14,
 ONE_REQ=15,ONE_WAIT=16,LOG_REQ=17,LOG_WAIT=18,
 G_REQ=19,G_WAIT=20,EG_REQ=21,EG_WAIT=22,OUTPUT=23;
 logic [4:0] phase;
 logic [7:0] drain;
 logic [31:0] a_reg,dt_reg,negative_A_reg,temp,ex;
 logic small_x,beta_done;
 wire activation_ready,activation_valid;
 wire [31:0] activation_data;
 wire accepted=start && start_ready;
 assign start_ready=phase==IDLE && drain==0 && activation_ready;
 assign out_valid=phase==OUTPUT && beta_done;
 QwenActivationFp32 sigmoid_b(.clk(clk),.reset(reset),.input_valid(accepted),.input_ready(activation_ready),
  .sigmoid(1'b1),.input_data(b),.out_valid(activation_valid),.out_ready(phase!=IDLE),.out_data(activation_data));
 logic alu_valid,alu_result_ready;wire alu_ready,alu_result_valid;
 logic [1:0] alu_op;logic [31:0] alu_a,alu_b;wire [31:0] alu_result_data;
 QwenFp32Alu alu(.clk(clk),.reset(reset),.req_valid(alu_valid),.req_ready(alu_ready),
  .req_op(alu_op),.req_a(alu_a),.req_b(alu_b),.result_valid(alu_result_valid),
  .result_ready(alu_result_ready),.result_data(alu_result_data));
 wire exp_valid,log_valid;wire [31:0] exp_data,log_data;
 fp32exp20 exponent(.aclk(clk),.s_axis_a_tvalid(phase==EX_REQ || phase==EG_REQ),.s_axis_a_tdata(temp),
  .m_axis_result_tvalid(exp_valid),.m_axis_result_tdata(exp_data));
 qwen_fp32log logarithm(.aclk(clk),.s_axis_a_tvalid(phase==LOG_REQ),.s_axis_a_tdata(temp),
  .m_axis_result_tvalid(log_valid),.m_axis_result_tdata(log_data));
 always_comb begin
  alu_valid=0;alu_result_ready=0;alu_op=0;alu_a=temp;alu_b=0;
  case(phase)
   X_REQ:begin alu_valid=1;alu_op=1;alu_a=a_reg;alu_b=dt_reg;end
   P1_REQ:begin alu_valid=1;alu_a=ex;alu_b=32'h3eaaaaab;end
   P2_REQ:begin alu_valid=1;alu_op=1;alu_b=32'hbf000000;end
   P3_REQ:begin alu_valid=1;alu_b=ex;end
   P4_REQ,ONE_REQ:begin alu_valid=1;alu_op=1;alu_b=32'h3f800000;end
   P5_REQ:begin alu_valid=1;alu_b=ex;end
   G_REQ:begin alu_valid=1;alu_b=negative_A_reg;end
   X_WAIT,P1_WAIT,P2_WAIT,P3_WAIT,P4_WAIT,P5_WAIT,ONE_WAIT,G_WAIT:alu_result_ready=1;
   default:begin end
  endcase
 end
 always_ff @(posedge clk)begin
  if(reset)begin phase<=IDLE;drain<=128;a_reg<=0;dt_reg<=0;negative_A_reg<=0;temp<=0;ex<=0;small_x<=0;beta_done<=0;decay<=0;beta<=0;end
  else begin
   if(drain!=0)drain<=drain-1'b1;
   if(activation_valid && phase!=IDLE)begin beta<=activation_data;beta_done<=1;end
   case(phase)
    IDLE:if(accepted)begin a_reg<=a;dt_reg<=dt_bias;negative_A_reg<=negative_exp_A;beta_done<=0;phase<=X_REQ;end
    X_REQ,P1_REQ,P2_REQ,P3_REQ,P4_REQ,P5_REQ,ONE_REQ,G_REQ:if(alu_ready)phase<=phase+1'b1;
    X_WAIT:if(alu_result_valid)begin
      temp<=alu_result_data;small_x<=alu_result_data[31] && alu_result_data>32'hc0800000;
      phase<=!alu_result_data[31] && alu_result_data>32'h41a00000 ? G_REQ : EX_REQ;
    end
    EX_REQ:phase<=EX_WAIT;
    EX_WAIT:if(exp_valid)begin ex<=exp_data;temp<=exp_data;phase<=small_x ? P1_REQ : ONE_REQ;end
    P1_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=P2_REQ;end
    P2_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=P3_REQ;end
    P3_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=P4_REQ;end
    P4_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=P5_REQ;end
    P5_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=G_REQ;end
    ONE_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=LOG_REQ;end
    LOG_REQ:phase<=LOG_WAIT;
    LOG_WAIT:if(log_valid)begin temp<=log_data;phase<=G_REQ;end
    G_WAIT:if(alu_result_valid)begin temp<=alu_result_data;phase<=EG_REQ;end
    EG_REQ:phase<=EG_WAIT;
    EG_WAIT:if(exp_valid)begin decay<=exp_data;phase<=OUTPUT;end
    OUTPUT:if(out_ready && beta_done)phase<=IDLE;
    default:begin end
   endcase
  end
 end
endmodule
