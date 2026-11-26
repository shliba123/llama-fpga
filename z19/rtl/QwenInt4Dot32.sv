`timescale 1ns/1ps
// 32 signed W4 x signed A16 products per accepted cycle. Exact integer sum.
// GROUP_BEATS consecutive accepted beats form one result (32/64/128 elements).
// Reserved result credits permit continuous input while output is stalled.
// Reset aborts this local pipeline; external DMA must be quiesced separately.
module QwenInt4Dot32 #(parameter integer GROUP_BEATS=4)(
 input logic clk,reset,
 input logic in_valid,output logic in_ready,
 input logic [127:0] in_weights,input logic [511:0] in_vector,
 output logic out_valid,input logic out_ready,output logic signed [31:0] out_sum
);
 localparam integer BW=GROUP_BEATS<2 ? 1 : $clog2(GROUP_BEATS);
 logic [BW-1:0] beat;
 logic [4:0] credits,count;
 logic [3:0] wr,rd;
 logic [5:0] valid_pipe,first_pipe,last_pipe;
 logic signed [19:0] products[0:31];
 logic signed [20:0] level1[0:15];
 logic signed [21:0] level2[0:7];
 logic signed [22:0] level3[0:3];
 logic signed [23:0] level4[0:1];
 logic signed [24:0] level5;
 logic signed [31:0] accumulator;
 logic signed [31:0] results[0:15];
 wire accept=in_valid && in_ready;
 wire pop=out_valid && out_ready;
 wire push=valid_pipe[5] && last_pipe[5] && !reset;
 wire signed [31:0] extended_sum={{7{level5[24]}},level5};
 wire signed [31:0] combined=first_pipe[5] ? extended_sum : accumulator+extended_sum;
 assign in_ready=!reset && (beat!=0 || credits<16);
 assign out_valid=!reset && count!=0;
 assign out_sum=results[rd];
 integer i;
 always_ff @(posedge clk)begin
  // Data pipelines deliberately have no reset or global clock enable.
  for(i=0;i<32;i=i+1)
   products[i]<=$signed(in_vector[i*16+:16])*$signed(in_weights[i*4+:4]);
  for(i=0;i<16;i=i+1)level1[i]<=$signed(products[i*2])+$signed(products[i*2+1]);
  for(i=0;i<8;i=i+1)level2[i]<=$signed(level1[i*2])+$signed(level1[i*2+1]);
  for(i=0;i<4;i=i+1)level3[i]<=$signed(level2[i*2])+$signed(level2[i*2+1]);
  for(i=0;i<2;i=i+1)level4[i]<=$signed(level3[i*2])+$signed(level3[i*2+1]);
  level5<=$signed(level4[0])+$signed(level4[1]);
  if(reset)begin
   beat<=0;credits<=0;count<=0;wr<=0;rd<=0;
   valid_pipe<=0;first_pipe<=0;last_pipe<=0;accumulator<=0;
  end else begin
   valid_pipe<={valid_pipe[4:0],accept};
   first_pipe<={first_pipe[4:0],accept && beat==0};
   last_pipe<={last_pipe[4:0],accept && beat==GROUP_BEATS-1};
   if(accept)beat<=beat==GROUP_BEATS-1 ? 0 : beat+1'b1;
   case({accept && beat==0,pop})
    2'b10:credits<=credits+1'b1;
    2'b01:credits<=credits-1'b1;
    default:begin end
   endcase
   case({push,pop})
    2'b10:count<=count+1'b1;
    2'b01:count<=count-1'b1;
    default:begin end
   endcase
   if(valid_pipe[5])accumulator<=combined;
   if(push)begin results[wr]<=combined;wr<=wr+1'b1;end
   if(pop)rd<=rd+1'b1;
  end
 end
endmodule
