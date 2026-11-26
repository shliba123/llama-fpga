`timescale 1ns/1ps
// FP32 row-major GEMV with AXI128 weight reads. Columns must be a multiple64.
// Outputs provisional until done&&!error; reset needs coordinated AXI reset.
module QwenDenseDmaFp32(
 input logic clk,reset,start,output logic start_ready,input logic [39:0] base_address,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [16:0] out_index,
 output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,input logic rlast,input logic [1:0] rresp
);
 typedef enum logic [2:0] {IDLE,CALC,CHECK,CORE_START,AR,READ,CORE_WAIT} phase_t;
 phase_t phase;logic [39:0] address;logic [9:0] columns;logic [16:0] rows;
 logic [28:0] total_beats;logic [24:0] bursts_left;logic [3:0] beat;logic failed,abort_core;
 wire core_ready,core_vector_ready,weight_ready,core_done;
 wire [17:0] row_count={1'b0,rows}+18'd1;
 wire [10:0] column_count={1'b0,columns}+11'd1;
 wire response_bad=rresp!=0 || rlast!=(beat==15);
 wire [40:0] end_address={1'b0,address}+({12'd0,total_beats}<<4)-41'd1;
 assign start_ready=phase==IDLE && core_ready && !abort_core && !reset;
 assign vector_ready=phase==IDLE && core_vector_ready && !abort_core && !reset;
 assign arvalid=phase==AR && !reset;assign araddr=address;assign arlen=15;assign arsize=4;assign arburst=1;
 assign rready=phase==READ && (failed || weight_ready) && !reset;
 QwenDenseFp32x4 core(.clk(clk),.reset(reset || abort_core),.start(phase==CORE_START),.start_ready(core_ready),
  .columns_minus_one(columns),.rows_minus_one(rows),.vector_valid(vector_valid && phase==IDLE && !abort_core),.vector_ready(core_vector_ready),.vector_index(vector_index),.vector_data(vector_data),
  .weight_valid(phase==READ && rvalid && !failed && !response_bad),.weight_ready(weight_ready),.weight_data(rdata),
  .out_valid(out_valid),.out_ready(out_ready),.out_data(out_data),.out_index(out_index),.done(core_done));
 always_ff @(posedge clk)begin
  if(reset)begin phase<=IDLE;address<=0;columns<=0;rows<=0;total_beats<=0;bursts_left<=0;beat<=0;failed<=0;abort_core<=0;done<=0;error<=0;end
  else begin
   done<=0;abort_core<=0;
   case(phase)
    IDLE:if(start && start_ready)begin address<=base_address;columns<=columns_minus_one;rows<=rows_minus_one;error<=0;failed<=0;phase<=CALC;end
    CALC:begin total_beats<=row_count*column_count;phase<=CHECK;end
    CHECK:if(address[7:0]!=0 || columns[3:0]!=15 || end_address[40])begin error<=1;done<=1;phase<=IDLE;end
     else begin bursts_left<=total_beats[28:4];phase<=CORE_START;end
    CORE_START:if(core_ready)phase<=AR;
    AR:if(arready)begin beat<=0;phase<=READ;end
    READ:if(rvalid && rready)begin
     if(response_bad && !failed)begin failed<=1;abort_core<=1;end
     if(beat==15)begin
      if(failed || response_bad)begin error<=1;done<=1;phase<=IDLE;end
      else if(bursts_left==1)phase<=CORE_WAIT;
      else begin bursts_left<=bursts_left-1'b1;address<=address+40'd256;phase<=AR;end
     end else beat<=beat+1'b1;
    end
    CORE_WAIT:if(core_done)begin done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
