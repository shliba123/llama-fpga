`timescale 1ns/1ps
// W4/A16 GEMV: row-major group128 blocks, each 80 bytes: FP32 scale + 12
// reserved zero bytes followed by 64 bytes of low-nibble-first signed weights.
// columns_minus_one retains the old ABI's units of four scalar columns.
module QwenDenseInt4x32(
 input logic clk,reset,start,output logic start_ready,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 input logic weight_valid,output logic weight_ready,input logic [127:0] weight_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [16:0] out_index,
 output logic [31:0] error_detail,
 output logic done,error
);
 typedef enum logic [2:0] {IDLE,QREAD,QFEED,QWAIT,RUN,WAIT_RESULT} phase_t;
 phase_t phase;
 (* ram_style="block" *)logic [31:0] raw_vector[0:4095];
 (* ram_style="block" *)logic [511:0] quant_vector[0:127];
 logic [31:0] raw_read;logic [511:0] vector_read;logic [127:0] packed_delay;
 logic signed [8:0] exponents[0:31];
 logic [11:0] qposition;logic [4:0] qgroup,last_group,weight_group;
 logic [16:0] weight_row,last_row,result_row;
 logic [2:0] chunk;logic [6:0] drain;logic reset_children,pipe_valid;
 wire child_reset=reset || reset_children;
 wire quant_ready,quant_valid,quant_done,quant_error;wire [6:0] quant_index;
 wire signed [15:0] quant_data;wire signed [8:0] quant_exponent;
 wire dot_ready,dot_valid,dot_output_ready;wire signed [31:0] dot_sum;
 wire scale_ready,scale_valid,scale_last;wire [31:0] scale_data;
 wire acc_valid,acc_last;wire [31:0] acc_data;
 logic [41:0] metadata[0:15];logic [3:0] mw,mr;logic [4:0] mc;
 logic [48:0] results[0:15];logic [3:0] wr,rd;logic [4:0] count,credits;
 wire accept=weight_valid && weight_ready;
 wire header_accept=accept && chunk==0;
 wire data_accept=accept && chunk!=0;
 wire bad_header=weight_data[127:32]!=0 || weight_data[31] || weight_data[30:23]==255;
 wire metadata_pop=dot_valid && dot_output_ready;
 wire result_push=acc_valid && acc_last && (phase==RUN || phase==WAIT_RESULT) && !reset;
 wire result_pop=out_valid && out_ready;
 wire [6:0] vector_address={weight_group,2'(chunk-1'b1)};
 assign start_ready=phase==IDLE && drain==0 && !reset_children && !reset;
 assign vector_ready=phase==IDLE && !start && !reset;
 assign weight_ready=phase==RUN && !reset && (chunk==0 ? (mc<16 && (weight_group!=0 || credits<16)) : (!pipe_valid || dot_ready));
 assign out_valid=count!=0 && !error && !reset;
 assign out_data=results[rd][31:0];assign out_index=results[rd][48:32];
 assign dot_output_ready=scale_ready && mc!=0;
 QwenBlockQuant16 quant(.clk(clk),.reset(child_reset),.in_valid(phase==QFEED),.in_ready(quant_ready),.in_data(raw_read),
 .out_valid(quant_valid),.out_ready(1'b1),.out_data(quant_data),.out_index(quant_index),.scale_exponent(quant_exponent),.done(quant_done),.error(quant_error));
 QwenInt4Dot32 dot(.clk(clk),.reset(child_reset),.in_valid(pipe_valid),.in_ready(dot_ready),.in_weights(packed_delay),.in_vector(vector_read),
 .out_valid(dot_valid),.out_ready(dot_output_ready),.out_sum(dot_sum));
 QwenIntScaleFp32 scale(.clk(clk),.reset(child_reset),.in_valid(dot_valid && mc!=0),.in_ready(scale_ready),.in_sum(dot_sum),
 .in_exponent(metadata[mr][40:32]),.in_scale(metadata[mr][31:0]),.in_last(metadata[mr][41]),
 .out_valid(scale_valid),.out_data(scale_data),.out_last(scale_last));
 qwen_fp32norm_acc accumulator(.aclk(clk),.aresetn(!child_reset),.s_axis_a_tvalid(scale_valid),.s_axis_a_tdata(scale_data),.s_axis_a_tlast(scale_last),
 .m_axis_result_tvalid(acc_valid),.m_axis_result_tlast(acc_last),.m_axis_result_tdata(acc_data));
 integer lane;
 always_ff @(posedge clk)begin
  if(vector_valid && vector_ready)raw_vector[vector_index]<=vector_data;
  raw_read<=raw_vector[qposition];
  for(lane=0;lane<32;lane=lane+1)
   if(quant_valid && quant_index[4:0]==5'(lane))quant_vector[{qgroup,quant_index[6:5]}][lane*16+:16]<=quant_data;
  if(data_accept)begin vector_read<=quant_vector[vector_address];packed_delay<=weight_data;end
  if(reset)begin
   phase<=IDLE;qposition<=0;qgroup<=0;last_group<=0;weight_group<=0;weight_row<=0;last_row<=0;result_row<=0;chunk<=0;
   drain<=96;reset_children<=0;pipe_valid<=0;mw<=0;mr<=0;mc<=0;wr<=0;rd<=0;count<=0;credits<=0;done<=0;error<=0;
  end else begin
   done<=0;reset_children<=0;if(drain!=0)drain<=drain-1'b1;
   if(pipe_valid && dot_ready)pipe_valid<=0;
   if(data_accept)pipe_valid<=1;
   case({header_accept,metadata_pop})2'b10:mc<=mc+1'b1;2'b01:mc<=mc-1'b1;default:begin end endcase
   if(header_accept)begin metadata[mw]<={weight_group==last_group,exponents[weight_group],weight_data[31:0]};mw<=mw+1'b1;end
   if(metadata_pop)mr<=mr+1'b1;
   case({header_accept && weight_group==0,result_pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({result_push,result_pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(result_push)begin results[wr]<={result_row,acc_data};result_row<=result_row+1'b1;wr<=wr+1'b1;end
   if(result_pop)begin rd<=rd+1'b1;if(out_index==last_row)begin phase<=IDLE;done<=1;end end
   case(phase)
    IDLE:if(start && start_ready)begin
     error<=0;
     if(columns_minus_one[4:0]!=31)begin error<=1;done<=1;end
     else begin
      last_group<=columns_minus_one[9:5];last_row<=rows_minus_one;qposition<=0;qgroup<=0;phase<=QREAD;
      weight_group<=0;weight_row<=0;result_row<=0;chunk<=0;mw<=0;mr<=0;mc<=0;wr<=0;rd<=0;count<=0;credits<=0;
     end
    end
    QREAD:phase<=QFEED;
    QFEED:if(quant_ready)begin
     if(qposition[6:0]==127)phase<=QWAIT;
     else begin qposition<=qposition+1'b1;phase<=QREAD;end
    end
    QWAIT:if(quant_done)begin
     exponents[qgroup]<=quant_exponent;
     if(quant_error)begin error<=1;done<=1;phase<=IDLE;reset_children<=1;drain<=96;end
     else if(qgroup==last_group)phase<=RUN;
     else begin qgroup<=qgroup+1'b1;qposition<=qposition+1'b1;phase<=QREAD;end
    end
    RUN:if(accept)begin
     if(chunk==0 && bad_header)begin
      error<=1;done<=1;phase<=IDLE;reset_children<=1;drain<=96;pipe_valid<=0;
      mw<=0;mr<=0;mc<=0;wr<=0;rd<=0;count<=0;credits<=0;
     end else if(chunk==4)begin
      chunk<=0;
      if(weight_group==last_group)begin weight_group<=0;if(weight_row==last_row)phase<=WAIT_RESULT;else weight_row<=weight_row+1'b1;end
      else weight_group<=weight_group+1'b1;
     end else chunk<=chunk+1'b1;
    end
    default:begin end
   endcase
  end
 end
// Diagnostic image only: local sticky event record, no functional feedback.
 always_ff @(posedge clk) begin
  if(reset) error_detail<=0;
  else begin
   if(phase==IDLE && start && start_ready && columns_minus_one[4:0]!=31) error_detail[5]<=1;
   if(phase==QWAIT && quant_done && quant_error) error_detail[3]<=1;
   if(phase==RUN && accept && chunk==0 && bad_header) error_detail[4]<=1;
  end
 end
endmodule
