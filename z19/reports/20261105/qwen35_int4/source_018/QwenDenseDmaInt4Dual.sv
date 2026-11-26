`timescale 1ns/1ps
// Two 32-lane engines, even/odd row stripes, independently outstanding AXI128.
// Stripes are padded to256 bytes; rows must be even. Merge retains original order.
module QwenDenseDmaInt4Dual(
 input logic clk,reset,start,output logic start_ready,input logic [39:0] base_address,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [16:0] out_index,
 output logic [31:0] error_detail,
 output logic done,error,
 output logic [1:0] arvalid,input logic [1:0] arready,output logic [79:0] araddr,
 output logic [15:0] arlen,output logic [5:0] arsize,output logic [3:0] arburst,
 input logic [1:0] rvalid,output logic [1:0] rready,input logic [255:0] rdata,input logic [1:0] rlast,input logic [3:0] rresp
);
 typedef enum logic [2:0] {IDLE,CALC,STRIDE,CHECK,LAUNCH,RUN} phase_t;
 phase_t phase;
 logic [39:0] base,stride;logic [23:0] stripe_groups;
 logic [9:0] columns;logic [16:0] rows;logic [17:0] received;logic [1:0] finished;
 wire [31:0] child_detail[0:1];
 wire [1:0] ready,vready,valid,child_done,child_error;wire [31:0] data[0:1];wire [16:0] index[0:1];
 wire [1:0] completed=finished|child_done;
 wire failed=error || (|(child_done & child_error));
 wire selected=received[0];
 wire pop=out_valid && out_ready;
 wire [40:0] end_address={1'b0,base}+({1'b0,stride}<<1)-41'd1;
 assign start_ready=phase==IDLE && (&ready) && !reset;
 assign vector_ready=phase==IDLE && (&vready) && !start && !reset;
 assign out_valid=phase==RUN && valid[selected] && !failed && !reset;
 assign out_data=data[selected];assign out_index=received[16:0];
 genvar c;
 generate for(c=0;c<2;c=c+1)begin:engines
  QwenDenseDmaInt4 engine(.clk(clk),.reset(reset),.start(phase==LAUNCH && (&ready)),.start_ready(ready[c]),
   .base_address(base+(c==0 ? 40'd0 : stride)),.columns_minus_one(columns),.rows_minus_one({1'b0,rows[16:1]}),
   .vector_valid(vector_valid && vector_ready),.vector_ready(vready[c]),.vector_index(vector_index),.vector_data(vector_data),
   .out_valid(valid[c]),.out_ready(failed || (phase==RUN && selected==1'(c) && out_ready)),.out_data(data[c]),.out_index(index[c]),
   .done(child_done[c]),.error(child_error[c]),.error_detail(child_detail[c]),
   .arvalid(arvalid[c]),.arready(arready[c]),.araddr(araddr[c*40+:40]),.arlen(arlen[c*8+:8]),.arsize(arsize[c*3+:3]),.arburst(arburst[c*2+:2]),
   .rvalid(rvalid[c]),.rready(rready[c]),.rdata(rdata[c*128+:128]),.rlast(rlast[c]),.rresp(rresp[c*2+:2]));
 end endgenerate
 always_ff @(posedge clk)begin
  if(reset)begin phase<=IDLE;base<=0;stride<=0;stripe_groups<=0;columns<=0;rows<=0;received<=0;finished<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin base<=base_address;columns<=columns_minus_one;rows<=rows_minus_one;received<=0;finished<=0;error<=0;phase<=CALC;end
    CALC:begin stripe_groups<=({2'b0,rows[16:1]}+18'd1)*({1'b0,columns[9:5]}+6'd1);phase<=STRIDE;end
    STRIDE:begin stride<=((({16'd0,stripe_groups}<<6)+({16'd0,stripe_groups}<<4)+40'd255)>>8)<<8;phase<=CHECK;end
    CHECK:if(base[7:0]!=0 || columns[4:0]!=31 || !rows[0] || end_address[40])begin error<=1;done<=1;phase<=IDLE;end
     else phase<=LAUNCH;
    LAUNCH:if(&ready)phase<=RUN;
    RUN:begin
     finished<=completed;if(failed)error<=1;
     if(pop)begin received<=received+1'b1;if(index[selected]!={1'b0,received[16:1]})error<=1;end
     if(&completed)begin
      if(!failed && received!=({1'b0,rows}+18'd1))error<=1;
      done<=1;phase<=IDLE;
     end
    end
    default:phase<=IDLE;
   endcase
  end
 end
 always_ff @(posedge clk) begin
  if(reset) error_detail<=0;
  else begin
   error_detail<=error_detail|child_detail[0]|child_detail[1];
   if(child_done[0] && child_error[0]) error_detail[16]<=1;
   if(child_done[1] && child_error[1]) error_detail[17]<=1;
   if(phase==CHECK && (base[7:0]!=0 || columns[4:0]!=31 || !rows[0] || end_address[40])) error_detail[6]<=1;
   if(phase==RUN && pop && index[selected]!={1'b0,received[16:1]}) error_detail[7]<=1;
   if(phase==RUN && (&completed) && !failed && received!=({1'b0,rows}+18'd1)) error_detail[8]<=1;
  end
 end
endmodule
