`timescale 1ns/1ps
// INT4 GEMV DMA with eight accepted read bursts in flight and a 256-beat
// reserved-capacity FIFO. ID0 responses must remain ordered. ARVALID is retained
// on errors until any already-presented request handshakes; all accepted reads
// drain before error completion. External reset requires coordinated AXI reset.
module QwenDenseDmaInt4(
 input logic clk,reset,start,output logic start_ready,input logic [39:0] base_address,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [16:0] out_index,
 output logic [31:0] error_detail,
 output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,input logic rlast,input logic [1:0] rresp
);
 typedef enum logic [2:0] {IDLE,CALC,BEATS,CHECK,CORE_START,ACTIVE} phase_t;
 phase_t phase;
 logic [39:0] address,cursor,request_address;logic [9:0] columns;logic [16:0] rows;
 logic [23:0] groups;logic [25:0] total_beats,issue_left;
 logic request_pending,failed,core_finished;logic [4:0] request_beats;
 logic [4:0] lengths[0:15];logic [3:0] aw,rr;logic [3:0] outstanding;logic [4:0] receive_index;
 (* ram_style="block" *)logic [127:0] fifo[0:255];
 logic [7:0] fw,fr;logic [8:0] count,reserved;
 logic head_valid;logic [127:0] head_data;
 logic [2:0] ingress_chunk;
 logic ingress_header_valid;
 logic [3:0] ingress_header_bad;
 wire [31:0] core_detail;
 wire core_ready,core_vector_ready,weight_ready,core_done,core_error,core_out_valid;
 wire [25:0] next_beats=issue_left>16 ? 26'd16 : issue_left;
 wire [40:0] end_address={1'b0,address}+({15'd0,total_beats}<<4)-41'd1;
 wire ar_accept=request_pending && arready && !reset;
 wire r_accept=rvalid && rready;
 wire receive_last=receive_index==lengths[rr]-1'b1;
 wire response_bad=rresp!=0 || rlast!=receive_last;
 wire core_pop=head_valid && weight_ready && phase==ACTIVE && !failed && !reset;
 wire fifo_pop=phase==ACTIVE && !failed && (!head_valid || core_pop) && count!=0 && !reset;
 wire fifo_push=r_accept && !failed && !response_bad;
 wire post_request=phase==ACTIVE && !failed && !request_pending && issue_left!=0 && outstanding<8 && ({1'b0,reserved}+{5'd0,next_beats[4:0]}<=256);
 wire fail_now=(r_accept && response_bad) || (core_done && core_error);
 assign start_ready=phase==IDLE && core_ready && !failed && !reset;
 assign vector_ready=phase==IDLE && core_vector_ready && !reset;
 assign arvalid=request_pending && !reset;assign araddr=request_address;assign arlen={3'd0,request_beats}-1'b1;assign arsize=4;assign arburst=1;
 assign rready=phase==ACTIVE && outstanding!=0 && (failed || count<256) && !reset;
 assign out_valid=core_out_valid && !failed && !reset;
 QwenDenseInt4x32 core(.clk(clk),.reset(reset || failed),.start(phase==CORE_START),.start_ready(core_ready),
 .columns_minus_one(columns),.rows_minus_one(rows),.vector_valid(vector_valid && phase==IDLE),.vector_ready(core_vector_ready),.vector_index(vector_index),.vector_data(vector_data),
 .weight_valid(head_valid && phase==ACTIVE && !failed),.weight_ready(weight_ready),.weight_data(head_data),
 .out_valid(core_out_valid),.out_ready(out_ready || failed),.out_data(out_data),.out_index(out_index),.done(core_done),.error(core_error),.error_detail(core_detail));
 always_ff @(posedge clk)begin
  if(fifo_push)fifo[fw]<=rdata;
  if(fifo_pop)head_data<=fifo[fr];
  if(reset)begin
   phase<=IDLE;address<=0;cursor<=0;request_address<=0;columns<=0;rows<=0;groups<=0;total_beats<=0;issue_left<=0;
   request_pending<=0;request_beats<=0;failed<=0;core_finished<=0;aw<=0;rr<=0;outstanding<=0;receive_index<=0;
   fw<=0;fr<=0;count<=0;reserved<=0;head_valid<=0;done<=0;error<=0;
  end else begin
   done<=0;
   if(core_pop)head_valid<=0;
   if(fifo_pop)begin head_valid<=1;fr<=fr+1'b1;end
   if(fifo_push)fw<=fw+1'b1;
   case({fifo_push,fifo_pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(!failed)begin
    case({post_request,core_pop})
     2'b10:reserved<=reserved+next_beats[8:0];
     2'b01:reserved<=reserved-1'b1;
     2'b11:reserved<=reserved+next_beats[8:0]-1'b1;
     default:begin end
    endcase
   end
   if(post_request)begin request_pending<=1;request_address<=cursor;request_beats<=next_beats[4:0];end
   if(ar_accept)begin
    request_pending<=0;cursor<=cursor+({35'd0,request_beats}<<4);issue_left<=issue_left-request_beats;
    lengths[aw]<=request_beats;aw<=aw+1'b1;
   end
   case({ar_accept,r_accept && receive_last})2'b10:outstanding<=outstanding+1'b1;2'b01:outstanding<=outstanding-1'b1;default:begin end endcase
   if(r_accept)begin
    if(receive_last)begin receive_index<=0;rr<=rr+1'b1;end
    else receive_index<=receive_index+1'b1;
   end
   if(phase==ACTIVE && core_done)core_finished<=1;
   case(phase)
    IDLE:if(start && start_ready)begin address<=base_address;columns<=columns_minus_one;rows<=rows_minus_one;error<=0;core_finished<=0;phase<=CALC;end
    CALC:begin groups<=({1'b0,rows}+18'd1)*({1'b0,columns[9:5]}+6'd1);phase<=BEATS;end
    BEATS:begin total_beats<=({2'd0,groups}<<2)+groups;phase<=CHECK;end
    CHECK:if(address[7:0]!=0 || columns[4:0]!=31 || end_address[40])begin error<=1;done<=1;phase<=IDLE;end
     else begin cursor<=address;issue_left<=total_beats;reserved<=0;count<=0;fw<=0;fr<=0;head_valid<=0;outstanding<=0;aw<=0;rr<=0;receive_index<=0;phase<=CORE_START;end
    CORE_START:if(core_ready)phase<=ACTIVE;
    ACTIVE:begin
     if(fail_now)begin failed<=1;error<=1;head_valid<=0;count<=0;reserved<=0;end
     if(failed && outstanding==0 && !request_pending)begin done<=1;phase<=IDLE;failed<=0;end
     else if(!failed && !fail_now && core_finished && issue_left==0 && outstanding==0 && !request_pending && reserved==0)begin done<=1;phase<=IDLE;end
    end
    default:phase<=IDLE;
   endcase
  end
 end
 // Observe accepted AXI data before FIFO storage. Registered partial checks
 // avoid adding the wide header comparison to functional handshake logic.
 always_ff @(posedge clk) begin
  if(reset) begin ingress_chunk<=0;ingress_header_valid<=0;ingress_header_bad<=0;end
  else begin
   ingress_header_valid<=fifo_push && ingress_chunk==0;
   ingress_header_bad<={rdata[127:96]!=0,rdata[95:64]!=0,rdata[63:32]!=0,
                       rdata[31] || rdata[30:23]==255};
   if(phase==CHECK) ingress_chunk<=0;
   else if(fifo_push) ingress_chunk<=ingress_chunk==4 ? 0 : ingress_chunk+1'b1;
  end
 end
 always_ff @(posedge clk) begin
  if(reset) error_detail<=0;
  else begin
   error_detail<=error_detail|core_detail;
   if(ingress_header_valid && (|ingress_header_bad)) error_detail[18]<=1;
   if(phase==CHECK && (address[7:0]!=0 || columns[4:0]!=31 || end_address[40])) error_detail[0]<=1;
   if(phase==ACTIVE && r_accept && rresp!=0) error_detail[1]<=1;
   if(phase==ACTIVE && r_accept && rlast!=receive_last) error_detail[2]<=1;
  end
 end
endmodule
