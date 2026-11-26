`timescale 1ns/1ps
// Four probability streams share one V head (256 FP32 elements per token).
// Interleaved dimensions cover the add latency; drain at each token boundary.
module QwenAttentionValue4 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic [CONTEXT_BITS-1:0] tokens_minus_one,
 input logic probability_valid,output logic probability_ready,input logic [127:0] probabilities,
 input logic value_valid,output logic value_ready,input logic [31:0] value_data,
 output logic out_valid,input logic out_ready,output logic [127:0] out_data,
 output logic [7:0] out_index,output logic done
);
 typedef enum logic [2:0] {IDLE,PROB,VALUE,DRAIN,READ_RESULT,OUTPUT} phase_t;
 phase_t phase;logic [6:0] reset_drain;logic [CONTEXT_BITS-1:0] token_index,last;
 logic [7:0] dimension,read_index;
 logic [127:0] probability;
 (* ram_style="block" *)logic [127:0] accum[0:255];
 logic [127:0] accum_read,product_delay;
 logic add_go;logic [7:0] mul_index[0:7],add_index[0:10],index_delay;
 wire [3:0] mul_valid,add_valid;wire [31:0] product[0:3],result[0:3];
 wire accept=value_valid && value_ready;
 assign start_ready=phase==IDLE && reset_drain==0 && !reset;
 assign probability_ready=phase==PROB && !reset;
 assign value_ready=phase==VALUE && !reset;
 assign out_valid=phase==OUTPUT && !reset;assign out_index=read_index;
 genvar h;
 generate for(h=0;h<4;h=h+1)begin:heads
  fp32mul8 multiplier(.aclk(clk),.s_axis_a_tvalid(accept),.s_axis_a_tdata(value_data),
   .s_axis_b_tvalid(accept),.s_axis_b_tdata(probability[h*32+:32]),
   .m_axis_result_tvalid(mul_valid[h]),.m_axis_result_tdata(product[h]));
  fp32add11 adder(.aclk(clk),.s_axis_a_tvalid(add_go),.s_axis_a_tdata(product_delay[h*32+:32]),
   .s_axis_b_tvalid(add_go),.s_axis_b_tdata(token_index==0 ? 32'd0 : accum_read[h*32+:32]),
   .m_axis_result_tvalid(add_valid[h]),.m_axis_result_tdata(result[h]));
 end endgenerate
 integer i;
 always_ff @(posedge clk)begin
  accum_read<=accum[mul_index[7]];
  if(phase==READ_RESULT)out_data<=accum[read_index];
  for(i=0;i<4;i=i+1)begin
   product_delay[i*32+:32]<=product[i];
   if(!reset && reset_drain==0 && add_valid[0] && (phase==VALUE || phase==DRAIN))
    accum[add_index[10]][i*32+:32]<=result[i];
  end
  mul_index[0]<=dimension;for(i=1;i<8;i=i+1)mul_index[i]<=mul_index[i-1];
  index_delay<=mul_index[7];add_index[0]<=index_delay;for(i=1;i<11;i=i+1)add_index[i]<=add_index[i-1];
  if(reset)begin phase<=IDLE;reset_drain<=64;token_index<=0;last<=0;dimension<=0;read_index<=0;probability<=0;add_go<=0;done<=0;end
  else begin
   done<=0;add_go<=mul_valid[0] && (phase==VALUE || phase==DRAIN) && reset_drain==0;
   if(reset_drain!=0)reset_drain<=reset_drain-1'b1;
   else case(phase)
    IDLE:if(start)begin last<=tokens_minus_one;token_index<=0;phase<=PROB;end
    PROB:if(probability_valid)begin probability<=probabilities;dimension<=0;phase<=VALUE;end
    VALUE:if(accept)begin dimension<=dimension+1'b1;if(dimension==255)phase<=DRAIN;end
    DRAIN:if(add_valid[0] && add_index[10]==255)begin
     if(token_index==last)begin read_index<=0;phase<=READ_RESULT;end
     else begin token_index<=token_index+1'b1;phase<=PROB;end
    end
    READ_RESULT:phase<=OUTPUT;
    OUTPUT:if(out_ready)begin
     if(read_index==255)begin phase<=IDLE;done<=1;end
     else begin read_index<=read_index+1'b1;phase<=READ_RESULT;end
    end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
