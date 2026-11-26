`timescale 1ns/1ps
// Four Q heads / one KV head; Q,K already normalized and rotated.
// External memory streams K then V in chronological token order.
// Output is before sigmoid output gate and o_proj.
module QwenFullAttentionCore4 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic [CONTEXT_BITS-1:0] tokens_minus_one,
 input logic query_valid,output logic query_ready,input logic [1:0] query_head,
 input logic [7:0] query_index,input logic [31:0] query_data,
 input logic key_valid,output logic key_ready,input logic [31:0] key_data,
 input logic value_valid,output logic value_ready,input logic [31:0] value_data,
 output logic out_valid,input logic out_ready,output logic [127:0] out_data,
 output logic [7:0] out_index,output logic done
);
 typedef enum logic [3:0] {IDLE,DOT_START,DOT_RUN,SOFT_START,SCORE_READ,SCORE_SEND,SOFT_WAIT,VALUE_START,PROB_READ,PROB_SEND,VALUE_RUN,VALUE_WAIT} phase_t;
 phase_t phase;logic [CONTEXT_BITS-1:0] last,index;logic [1:0] head;logic [7:0] dimension;
 localparam integer POSITIONS = 1 << CONTEXT_BITS;
 localparam integer SOFT_BITS = CONTEXT_BITS > 11 ? CONTEXT_BITS : 11;
 (* ram_style="block" *)logic [127:0] scores[0:POSITIONS-1],probabilities_mem[0:POSITIONS-1];
 logic [127:0] scores_read,probability_read;
 wire dot_ready,dot_valid,dot_done,dot_query_ready;wire [CONTEXT_BITS-1:0] dot_index;wire [127:0] dot_scores;
 wire soft_busy,soft_ready,soft_valid,soft_done;wire [31:0] soft_data;wire [SOFT_BITS-1:0] soft_index;
 wire val_ready,prob_ready,val_done;
 assign start_ready=phase==IDLE && dot_ready && !soft_busy && val_ready;
 assign query_ready=phase==IDLE && dot_query_ready && !reset;
 QwenAttentionDot4 #(.CONTEXT_BITS(CONTEXT_BITS)) dot(.clk(clk),.reset(reset),.start(phase==DOT_START),.start_ready(dot_ready),.tokens_minus_one(last),
  .query_valid(query_valid && phase==IDLE),.query_ready(dot_query_ready),.query_head(query_head),.query_index(query_index),.query_data(query_data),
  .key_valid(key_valid),.key_ready(key_ready),.key_data(key_data),
  .out_valid(dot_valid),.out_ready(1'b1),.out_index(dot_index),.out_scores(dot_scores),.done(dot_done));
 QwenSoftmaxFp32 #(.AW(SOFT_BITS)) softmax(.clk(clk),.reset(reset),.start(phase==SOFT_START),.length_minus_one(SOFT_BITS'(last)),
  .in_valid(phase==SCORE_SEND),.in_ready(soft_ready),.in_data(scores_read[head*32+:32]),
  .out_valid(soft_valid),.out_ready(1'b1),.out_data(soft_data),.out_index(soft_index),.busy(soft_busy),.done(soft_done));
 QwenAttentionValue4 #(.CONTEXT_BITS(CONTEXT_BITS)) value_unit(.clk(clk),.reset(reset),.start(phase==VALUE_START),.start_ready(val_ready),.tokens_minus_one(last),
  .probability_valid(phase==PROB_SEND),.probability_ready(prob_ready),.probabilities(probability_read),
  .value_valid(value_valid),.value_ready(value_ready),.value_data(value_data),
  .out_valid(out_valid),.out_ready(out_ready),.out_data(out_data),.out_index(out_index),.done(val_done));
 integer bank;
 always_ff @(posedge clk)begin
  if(dot_valid && !reset)scores[dot_index]<=dot_scores;
  // Static32-bit write lanes infer four BRAM banks. A variable part-select
  // here was mapped to128 one-bit banks (128 RAMB18) by Vivado2024.1.
  for(bank=0;bank<4;bank=bank+1)
   if(soft_valid && !reset && head==2'(bank))probabilities_mem[soft_index[CONTEXT_BITS-1:0]][bank*32+:32]<=soft_data;
  if(phase==SCORE_READ)scores_read<=scores[index];
  if(phase==PROB_READ)probability_read<=probabilities_mem[index];
  if(reset)begin phase<=IDLE;last<=0;index<=0;head<=0;dimension<=0;done<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin last<=tokens_minus_one;phase<=DOT_START;end
    DOT_START:if(dot_ready)phase<=DOT_RUN;
    DOT_RUN:if(dot_done)begin head<=0;phase<=SOFT_START;end
    SOFT_START:if(!soft_busy)begin index<=0;phase<=SCORE_READ;end
    SCORE_READ:phase<=SCORE_SEND;
    SCORE_SEND:if(soft_ready)begin if(index==last)phase<=SOFT_WAIT;else begin index<=index+1'b1;phase<=SCORE_READ;end end
    SOFT_WAIT:if(soft_done)begin if(head==3)phase<=VALUE_START;else begin head<=head+1'b1;phase<=SOFT_START;end end
    VALUE_START:if(val_ready)begin index<=0;phase<=PROB_READ;end
    PROB_READ:phase<=PROB_SEND;
    PROB_SEND:if(prob_ready)begin dimension<=0;phase<=VALUE_RUN;end
    VALUE_RUN:if(value_valid && value_ready)begin
     dimension<=dimension+1'b1;
     if(dimension==255)begin if(index==last)phase<=VALUE_WAIT;else begin index<=index+1'b1;phase<=PROB_READ;end end
    end
    VALUE_WAIT:if(val_done)begin phase<=IDLE;done<=1;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
