`timescale 1ns/1ps
// One native KV head,256FP32 elements/vector. Command store writes the uploaded
// vector at token_index; command read streams vectors0..token_index inclusive.
// Use distinct base_address commands for K and V. No hidden valid-length state.
// Reset requires quiescent AXI or coordinated fabric reset. Failed commands
// invalidate their consumer; prior output vectors/writes are not rolled back.
module QwenKvCacheFp32 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic store,
 input logic [39:0] base_address,input logic [CONTEXT_BITS-1:0] token_index,
 input logic load_valid,output logic load_ready,input logic [7:0] load_index,input logic [31:0] load_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,
 output logic [CONTEXT_BITS-1:0] out_token,output logic [7:0] out_index,output logic done,error,
 output logic  arvalid,
 input logic  arready,
 output logic [39:0] araddr,
 output logic [7:0] arlen,
 output logic [2:0] arsize,
 output logic [1:0] arburst,
 input logic  rvalid,
 output logic  rready,
 input logic [127:0] rdata,
 input logic  rlast,
 input logic [1:0] rresp,
 output logic  awvalid,
 input logic  awready,
 output logic [39:0] awaddr,
 output logic [7:0] awlen,
 output logic [2:0] awsize,
 output logic [1:0] awburst,
 output logic  wvalid,
 input logic  wready,
 output logic [127:0] wdata,
 output logic [15:0] wstrb,
 output logic  wlast,
 input logic  bvalid,
 output logic  bready,
 input logic [1:0] bresp
);
 typedef enum logic [3:0] {IDLE,CHECK,DMA_ADDR,DMA_START,DMA_WAIT,READ_WORD,SEND} phase_t;
 phase_t phase;logic saved_store;logic [39:0] base,dma_address;logic [CONTEXT_BITS-1:0] last,position;logic [7:0] dimension;
 (* ram_style="block" *)logic [127:0] memory[0:63];logic [127:0] read_word,dma_read_data;
 wire dma_ready,dma_done,dma_error,local_write_valid;wire [5:0] local_write_index,local_read_index;wire [127:0] local_write_data;
 wire [40:0] end_address={1'b0,base}+(41'(last)<<10)+41'd1023;
 assign start_ready=phase==IDLE && dma_ready && !reset;
 assign load_ready=phase==IDLE && !start && !reset;
 assign out_valid=phase==SEND && !reset;assign out_data=read_word[dimension[1:0]*32+:32];
 assign out_token=position;assign out_index=dimension;
 QwenStateDmaWide #(.BURSTS(4)) dma(.clk(clk),.reset(reset),.start(phase==DMA_START),.start_ready(dma_ready),
  .store(saved_store),.base_address(dma_address),.done(dma_done),.error(dma_error),
  .local_write_valid(local_write_valid),.local_write_ready(1'b1),.local_write_index(local_write_index),.local_write_data(local_write_data),
  .local_read_index(local_read_index),.local_read_data(dma_read_data),
 .arvalid(arvalid),
 .arready(arready),
 .araddr(araddr),
 .arlen(arlen),
 .arsize(arsize),
 .arburst(arburst),
 .rvalid(rvalid),
 .rready(rready),
 .rdata(rdata),
 .rlast(rlast),
 .rresp(rresp),
 .awvalid(awvalid),
 .awready(awready),
 .awaddr(awaddr),
 .awlen(awlen),
 .awsize(awsize),
 .awburst(awburst),
 .wvalid(wvalid),
 .wready(wready),
 .wdata(wdata),
 .wstrb(wstrb),
 .wlast(wlast),
 .bvalid(bvalid),
 .bready(bready),
 .bresp(bresp));
 integer lane;
 always_ff @(posedge clk)begin
  dma_read_data<=memory[local_read_index];
  if(phase==READ_WORD)read_word<=memory[dimension[7:2]];
  for(lane=0;lane<4;lane=lane+1)begin
   if(local_write_valid && !reset)memory[local_write_index][lane*32+:32]<=local_write_data[lane*32+:32];
   else if(load_valid && load_ready && load_index[1:0]==2'(lane))memory[load_index[7:2]][lane*32+:32]<=load_data;
  end
  if(reset)begin phase<=IDLE;saved_store<=0;base<=0;dma_address<=0;last<=0;position<=0;dimension<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin saved_store<=store;base<=base_address;last<=token_index;position<=store ? token_index : '0;error<=0;phase<=CHECK;end
    CHECK:if(base[7:0]!=0 || end_address[40])begin error<=1;done<=1;phase<=IDLE;end else phase<=DMA_ADDR;
    DMA_ADDR:begin dma_address<=base+(40'(position)<<10);phase<=DMA_START;end
    DMA_START:if(dma_ready)phase<=DMA_WAIT;
    DMA_WAIT:if(dma_done)begin
     if(dma_error || saved_store)begin error<=dma_error;done<=1;phase<=IDLE;end
     else begin dimension<=0;phase<=READ_WORD;end
    end
    READ_WORD:phase<=SEND;
    SEND:if(out_ready)begin
     if(dimension==255)begin
      if(position==last)begin done<=1;phase<=IDLE;end
      else begin position<=position+1'b1;phase<=DMA_ADDR;end
     end else begin dimension<=dimension+1'b1;phase<=READ_WORD;end
    end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
