`timescale 1ns/1ps
// OriginalFP32 final RMSNorm and tied vocab GEMV, two shards, greedy top1.
// ROWS defaults124160/core. Token/logit are valid only at successful completion.
module QwenOutputHeadPair #(parameter ROWS=124160,parameter INT4=0)(
 input logic clk,reset,start,output logic start_ready,input logic [79:0] weight_base,
 input logic vector_valid,output logic vector_ready,input logic [9:0] vector_index,input logic [31:0] vector_data,
 input logic gamma_valid,output logic gamma_ready,input logic [9:0] gamma_index,input logic [31:0] gamma_data,
 output logic out_valid,input logic out_ready,output logic [17:0] out_token,output logic [31:0] out_logit,
 output logic done,error,
 output logic [1:0] arvalid,input logic [1:0] arready,output logic [79:0] araddr,
 output logic [15:0] arlen,output logic [5:0] arsize,output logic [3:0] arburst,
 input logic [1:0] rvalid,output logic [1:0] rready,input logic [255:0] rdata,input logic [1:0] rlast,input logic [3:0] rresp
,
 output logic [1:0] x_arvalid,
 input logic [1:0] x_arready,
 output logic [79:0] x_araddr,
 output logic [15:0] x_arlen,
 output logic [5:0] x_arsize,
 output logic [3:0] x_arburst,
 input logic [1:0] x_rvalid,
 output logic [1:0] x_rready,
 input logic [255:0] x_rdata,
 input logic [1:0] x_rlast,
 input logic [3:0] x_rresp
);
 typedef enum logic [3:0] {IDLE,NORM_START,NORM_READ,NORM_SEND,NORM_DRAIN,DOT_ARM,DOT_START,DOT_RUN,FINALIZE,OUTPUT} phase_t;
 phase_t phase;logic [79:0] bases;logic [9:0] feed_index;
 (* ram_style="block" *)logic [31:0] hidden[0:1023],gamma[0:1023];logic [31:0] x_read,gamma_read;
 wire n_ready,n_input_ready,n_valid,n_done;wire [9:0] n_index;wire [31:0] n_data;
 wire [1:0] d_ready,d_vector_ready,d_valid,d_done,d_error;wire [16:0] d_index[0:1];wire [31:0] d_data[0:1];
 logic [1:0] finished,failed,record_valid,nonfinite;
 logic [31:0] record_data[0:1],best_data[0:1];logic [16:0] record_index[0:1],best_index[0:1];logic [17:0] seen[0:1];
 function automatic greater(input logic [31:0] a,b);
  if(a[30:0]==0 && b[30:0]==0)greater=0;
  else if(a[31]!=b[31])greater=!a[31];
  else if(a[31])greater=a[30:0]<b[30:0];
  else greater=a[30:0]>b[30:0];
 endfunction
 assign start_ready=phase==IDLE && n_ready && (&d_ready) && !reset;
 assign vector_ready=phase==IDLE && !start && !reset;assign gamma_ready=vector_ready;
 assign out_valid=phase==OUTPUT && !reset;
 QwenVectorNormFp32 norm(.clk(clk),.reset(reset),.start(phase==NORM_START),.start_ready(n_ready),
  .length_minus_one(10'd1023),.variance_scale(32'h3a800000),.epsilon(32'h358637bd),.post_scale(32'h3f800000),
  .input_valid(phase==NORM_SEND),.input_ready(n_input_ready),.input_data(x_read),.input_gamma(gamma_read),
  .out_valid(n_valid),.out_ready(phase==NORM_DRAIN && (&d_vector_ready)),.out_index(n_index),.out_data(n_data),.done(n_done));
 genvar c;
 generate for(c=0;c<2;c=c+1)begin:cores
  QwenDenseSelect #(.INT4(INT4)) dense(.x_arvalid(x_arvalid[c*1+:1]),.x_arready(x_arready[c*1+:1]),.x_araddr(x_araddr[c*40+:40]),.x_arlen(x_arlen[c*8+:8]),.x_arsize(x_arsize[c*3+:3]),.x_arburst(x_arburst[c*2+:2]),.x_rvalid(x_rvalid[c*1+:1]),.x_rready(x_rready[c*1+:1]),.x_rdata(x_rdata[c*128+:128]),.x_rlast(x_rlast[c*1+:1]),.x_rresp(x_rresp[c*2+:2]),.clk(clk),.reset(reset),.start(phase==DOT_START),.start_ready(d_ready[c]),.base_address(bases[c*40+:40]),
   .columns_minus_one(10'd255),.rows_minus_one(17'(ROWS-1)),
   .vector_valid(phase==NORM_DRAIN && n_valid && (&d_vector_ready)),.vector_ready(d_vector_ready[c]),.vector_index({2'd0,n_index}),.vector_data(n_data),
   .out_valid(d_valid[c]),.out_ready(phase==DOT_RUN),.out_data(d_data[c]),.out_index(d_index[c]),.done(d_done[c]),.error(d_error[c]),
   .arvalid(arvalid[c]),.arready(arready[c]),.araddr(araddr[c*40+:40]),.arlen(arlen[c*8+:8]),.arsize(arsize[c*3+:3]),.arburst(arburst[c*2+:2]),
   .rvalid(rvalid[c]),.rready(rready[c]),.rdata(rdata[c*128+:128]),.rlast(rlast[c]),.rresp(rresp[c*2+:2]));
 end endgenerate
 integer i;
 always_ff @(posedge clk)begin
  if(vector_valid && vector_ready)hidden[vector_index]<=vector_data;
  if(gamma_valid && gamma_ready)gamma[gamma_index]<=gamma_data;
  if(phase==NORM_READ)begin x_read<=hidden[feed_index];gamma_read<=gamma[feed_index];end
  if(reset)begin phase<=IDLE;bases<=0;feed_index<=0;finished<=0;failed<=0;record_valid<=0;nonfinite<=0;done<=0;error<=0;out_token<=0;out_logit<=0;
   for(i=0;i<2;i=i+1)begin best_data[i]<=32'hff800000;best_index[i]<=0;seen[i]<=0;record_data[i]<=0;record_index[i]<=0;end
  end else begin
   done<=0;
   for(i=0;i<2;i=i+1)begin
    record_valid[i]<=phase==DOT_RUN && d_valid[i];
    if(phase==DOT_RUN && d_valid[i])begin record_data[i]<=d_data[i];record_index[i]<=d_index[i];end
    if(record_valid[i])begin
     seen[i]<=seen[i]+1'b1;
     if(record_data[i][30:23]==255 || {1'b0,record_index[i]}!=seen[i])nonfinite[i]<=1;
     else if(greater(record_data[i],best_data[i]))begin best_data[i]<=record_data[i];best_index[i]<=record_index[i];end
    end
   end
   if(phase==DOT_RUN)begin finished<=finished | d_done;failed<=failed | (d_done & d_error);end
   case(phase)
    IDLE:if(start && start_ready)begin bases<=weight_base;finished<=0;failed<=0;nonfinite<=0;error<=0;phase<=NORM_START;
     for(i=0;i<2;i=i+1)begin best_data[i]<=32'hff800000;best_index[i]<=0;seen[i]<=0;end
    end
    NORM_START:if(n_ready)begin feed_index<=0;phase<=NORM_READ;end
    NORM_READ:phase<=NORM_SEND;
    NORM_SEND:if(n_input_ready)begin if(feed_index==1023)phase<=NORM_DRAIN;else begin feed_index<=feed_index+1'b1;phase<=NORM_READ;end end
    NORM_DRAIN:if(n_done)phase<=DOT_ARM;
    DOT_ARM:if(&d_ready)phase<=DOT_START;
    DOT_START:phase<=DOT_RUN;
    DOT_RUN:if(&(finished | d_done))phase<=FINALIZE;
    FINALIZE:if(record_valid==0)begin
     if((|failed) || (|nonfinite) || seen[0]!=18'(ROWS) || seen[1]!=18'(ROWS))begin error<=1;done<=1;phase<=IDLE;end
     else begin
      if(greater(best_data[1],best_data[0]))begin out_token<=18'(ROWS)+{1'b0,best_index[1]};out_logit<=best_data[1];end
      else begin out_token<={1'b0,best_index[0]};out_logit<=best_data[0];end
      phase<=OUTPUT;
     end
    end
    OUTPUT:if(out_ready)begin done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
