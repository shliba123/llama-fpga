`timescale 1ns/1ps
// Host parameter stream DMA with eight accepted read bursts and a 256-beat
// reserved-capacity FIFO. ID0 responses must remain ordered. ARVALID is retained
// on errors until any already-presented request handshakes; all accepted reads
// drain before error completion. External reset requires coordinated AXI reset.
module QwenHostStreamDma(
 input logic clk,reset,start,output logic start_ready,input logic [39:0] base_address,
 input logic [16:0] word_count,input logic [1:0] destination_kind,input logic [19:0] destination_index,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [1:0] out_kind,output logic [19:0] out_index,output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,input logic rlast,input logic [1:0] rresp
);
 typedef enum logic [2:0] {IDLE,CALC,CHECK,ACTIVE} phase_t;
 phase_t phase;
 logic [39:0] address,cursor,request_address;logic [16:0] words,sent;logic [20:0] end_index;logic [1:0] lane;
 logic [25:0] total_beats,issue_left;
 logic request_pending,failed;logic [4:0] request_beats;
 logic [4:0] lengths[0:15];logic [3:0] aw,rr;logic [3:0] outstanding;logic [4:0] receive_index;
 (* ram_style="block" *)logic [127:0] fifo[0:255];
 logic [7:0] fw,fr;logic [8:0] count,reserved;
 logic head_valid;logic [127:0] head_data;
 wire word_pop=out_valid && out_ready;
 wire [25:0] next_beats=issue_left>16 ? 26'd16 : issue_left;
 wire [40:0] end_address={1'b0,address}+({15'd0,total_beats}<<4)-41'd1;
 wire ar_accept=request_pending && arready && !reset;
 wire r_accept=rvalid && rready;
 wire receive_last=receive_index==lengths[rr]-1'b1;
 wire response_bad=rresp!=0 || rlast!=receive_last;
 wire core_pop=word_pop && lane==3;
 wire fifo_pop=phase==ACTIVE && !failed && (!head_valid || core_pop) && count!=0 && !reset;
 wire fifo_push=r_accept && !failed && !response_bad;
 wire post_request=phase==ACTIVE && !failed && !request_pending && issue_left!=0 && outstanding<8 && ({1'b0,reserved}+{5'd0,next_beats[4:0]}<=256);
 wire fail_now=r_accept && response_bad;
 assign start_ready=phase==IDLE && !failed && !reset;
 assign arvalid=request_pending && !reset;assign araddr=request_address;assign arlen={3'd0,request_beats}-1'b1;assign arsize=4;assign arburst=1;
 assign rready=phase==ACTIVE && outstanding!=0 && (failed || count<256) && !reset;
 assign out_valid=head_valid && phase==ACTIVE && !failed && !reset;
 assign out_data=head_data[lane*32+:32];
 always_ff @(posedge clk)begin
  if(fifo_push)fifo[fw]<=rdata;
  if(fifo_pop)head_data<=fifo[fr];
  if(reset)begin
   phase<=IDLE;address<=0;cursor<=0;request_address<=0;words<=0;sent<=0;end_index<=0;lane<=0;out_kind<=0;out_index<=0;total_beats<=0;issue_left<=0;
   request_pending<=0;request_beats<=0;failed<=0;aw<=0;rr<=0;outstanding<=0;receive_index<=0;
   fw<=0;fr<=0;count<=0;reserved<=0;head_valid<=0;done<=0;error<=0;
  end else begin
   done<=0;
   if(word_pop)begin lane<=lane+1'b1;sent<=sent+1'b1;out_index<=out_index+1'b1;end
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
   case(phase)
    IDLE:if(start && start_ready)begin
     address<=base_address;words<=word_count;out_kind<=destination_kind;out_index<=destination_index;
     sent<=0;lane<=0;error<=0;phase<=CALC;
    end
    CALC:begin total_beats<={11'd0,words[16:2]};end_index<={1'b0,out_index}+{4'd0,words}-21'd1;phase<=CHECK;end
    CHECK:if(address[7:0]!=0 || words==0 || words>65536 || words[1:0]!=0 || end_address[40] || end_index[20])begin error<=1;done<=1;phase<=IDLE;end
     else begin cursor<=address;issue_left<=total_beats;reserved<=0;count<=0;fw<=0;fr<=0;head_valid<=0;outstanding<=0;aw<=0;rr<=0;receive_index<=0;phase<=ACTIVE;end
    ACTIVE:begin
     if(fail_now)begin failed<=1;error<=1;head_valid<=0;count<=0;reserved<=0;end
     if(failed && outstanding==0 && !request_pending)begin done<=1;phase<=IDLE;failed<=0;end
     else if(!failed && !fail_now && sent==words && issue_left==0 && outstanding==0 && !request_pending && reserved==0)begin done<=1;phase<=IDLE;end
    end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
