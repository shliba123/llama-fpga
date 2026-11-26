`timescale 1ns/1ps
// Single-head transaction: optional state load -> compute -> state writeback.
// Q/K/V vectors and scalar decay/beta are provided by upstream operators.
module QwenDeltaTile #(parameter PIPELINED=0) (
 input logic clk,reset,
 input logic vector_valid,output logic vector_ready,input logic [1:0] vector_kind,
 input logic [6:0] vector_index,input logic [31:0] vector_data,
 input logic start,output logic start_ready,input logic clear_state,
 input logic [39:0] base_address,input logic [31:0] decay,beta,
 output logic out_valid,input logic out_ready,output logic [6:0] out_index,
 output logic [31:0] out_data,output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,
 input logic rlast,input logic [1:0] rresp,
 output logic awvalid,input logic awready,output logic [39:0] awaddr,
 output logic [7:0] awlen,output logic [2:0] awsize,output logic [1:0] awburst,
 output logic wvalid,input logic wready,output logic [127:0] wdata,
 output logic [15:0] wstrb,output logic wlast,
 input logic bvalid,output logic bready,input logic [1:0] bresp
);
 localparam IDLE=0,LOAD_START=1,LOAD_WAIT=2,RUN_START=3,RUN_WAIT=4,SAVE_START=5,SAVE_WAIT=6;
 logic [2:0] phase;
 logic [39:0] saved_base;
 logic saved_clear;
 logic [31:0] saved_decay,saved_beta;
 wire load_valid,load_ready,head_start,head_ready,head_done;
 wire [1:0] load_kind;
 wire [13:0] load_index,local_write_index,local_read_index;
 wire [31:0] load_data,local_write_data,local_read_data;
 wire [11:0] wide_write_index,wide_read_index;
 wire [127:0] wide_write_data,wide_read_data;
 wire wide_write_valid,wide_head_ready;
 wire local_write_valid,local_write_ready,dma_start,dma_ready,dma_done,dma_error;
 assign start_ready=phase==IDLE;
 assign vector_ready=phase==IDLE && !start && load_ready && vector_kind!=0;
 assign load_valid=phase==LOAD_WAIT ? local_write_valid : vector_valid && vector_ready;
 assign load_kind=phase==LOAD_WAIT ? 2'd0 : vector_kind;
 assign load_index=phase==LOAD_WAIT ? local_write_index : {7'd0,vector_index};
 assign load_data=phase==LOAD_WAIT ? local_write_data : vector_data;
 assign local_write_ready=phase==LOAD_WAIT && load_ready;
 assign head_start=phase==RUN_START && head_ready;
 assign dma_start=(phase==LOAD_START || phase==SAVE_START) && dma_ready;
 generate if(PIPELINED==2)begin : vector4
 QwenDeltaHeadPipeline4 head(.clk(clk),.reset(reset),.load_valid(load_valid),.load_ready(load_ready),
  .load_kind(load_kind),.load_index(load_index),.load_data(load_data),
  .state_read_index({wide_read_index,2'd0}),.state_read_data(local_read_data),
  .block_load_valid(wide_write_valid && phase==LOAD_WAIT),.block_load_ready(wide_head_ready),
  .block_load_index(wide_write_index),.block_load_data(wide_write_data),.state_read_block(wide_read_data),
  .start(head_start),.start_ready(head_ready),.clear_state(saved_clear),.decay(saved_decay),.beta(saved_beta),
  .out_valid(out_valid),.out_ready(out_ready),.out_index(out_index),.out_data(out_data),.done(head_done));
 end else if(PIPELINED!=0)begin : pipelined
 QwenDeltaHeadPipeline head(.clk(clk),.reset(reset),.load_valid(load_valid),.load_ready(load_ready),
  .load_kind(load_kind),.load_index(load_index),.load_data(load_data),
  .state_read_index({wide_read_index,2'd0}),.state_read_data(local_read_data),
  .block_load_valid(wide_write_valid && phase==LOAD_WAIT),.block_load_ready(wide_head_ready),
  .block_load_index(wide_write_index),.block_load_data(wide_write_data),.state_read_block(wide_read_data),
  .start(head_start),.start_ready(head_ready),.clear_state(saved_clear),.decay(saved_decay),.beta(saved_beta),
  .out_valid(out_valid),.out_ready(out_ready),.out_index(out_index),.out_data(out_data),.done(head_done));
 end else begin : serial
 QwenDeltaHeadFp32 head(.clk(clk),.reset(reset),.load_valid(load_valid),.load_ready(load_ready),
  .load_kind(load_kind),.load_index(load_index),.load_data(load_data),
  .state_read_index(local_read_index),.state_read_data(local_read_data),
  .start(head_start),.start_ready(head_ready),.clear_state(saved_clear),.decay(saved_decay),.beta(saved_beta),
  .out_valid(out_valid),.out_ready(out_ready),.out_index(out_index),.out_data(out_data),.done(head_done));
 end endgenerate
 generate if(PIPELINED!=0)begin : wide_dma
 assign local_write_valid=0;assign local_write_index=0;assign local_write_data=0;assign local_read_index=0;
 QwenStateDmaWide dma(.clk(clk),.reset(reset),.start(dma_start),.start_ready(dma_ready),
  .store(phase==SAVE_START || phase==SAVE_WAIT),.base_address(saved_base),.done(dma_done),.error(dma_error),
  .local_write_valid(wide_write_valid),.local_write_ready(wide_head_ready && phase==LOAD_WAIT),
  .local_write_index(wide_write_index),.local_write_data(wide_write_data),
  .local_read_index(wide_read_index),.local_read_data(wide_read_data),
  .arvalid(arvalid),.arready(arready),.araddr(araddr),.arlen(arlen),.arsize(arsize),.arburst(arburst),
  .rvalid(rvalid),.rready(rready),.rdata(rdata),.rlast(rlast),.rresp(rresp),
  .awvalid(awvalid),.awready(awready),.awaddr(awaddr),.awlen(awlen),.awsize(awsize),.awburst(awburst),
  .wvalid(wvalid),.wready(wready),.wdata(wdata),.wstrb(wstrb),.wlast(wlast),
  .bvalid(bvalid),.bready(bready),.bresp(bresp));
 end else begin : narrow_dma
 QwenStateDma dma(.clk(clk),.reset(reset),.start(dma_start),.start_ready(dma_ready),
  .store(phase==SAVE_START || phase==SAVE_WAIT),.base_address(saved_base),.done(dma_done),.error(dma_error),
  .local_write_valid(local_write_valid),.local_write_ready(local_write_ready),
  .local_write_index(local_write_index),.local_write_data(local_write_data),
  .local_read_index(local_read_index),.local_read_data(local_read_data),
  .arvalid(arvalid),.arready(arready),.araddr(araddr),.arlen(arlen),.arsize(arsize),.arburst(arburst),
  .rvalid(rvalid),.rready(rready),.rdata(rdata),.rlast(rlast),.rresp(rresp),
  .awvalid(awvalid),.awready(awready),.awaddr(awaddr),.awlen(awlen),.awsize(awsize),.awburst(awburst),
  .wvalid(wvalid),.wready(wready),.wdata(wdata),.wstrb(wstrb),.wlast(wlast),
  .bvalid(bvalid),.bready(bready),.bresp(bresp));
 end endgenerate
 always_ff @(posedge clk) begin
  if(reset)begin phase<=IDLE;done<=0;error<=0;saved_base<=0;saved_clear<=0;saved_decay<=0;saved_beta<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start)begin
      saved_base<=base_address;saved_clear<=clear_state;saved_decay<=decay;saved_beta<=beta;error<=0;
      if(base_address[7:0]!=0 || base_address>40'hffffff0000)begin error<=1;done<=1;end
      else phase<=clear_state ? RUN_START : LOAD_START;
    end
    LOAD_START:if(dma_ready)phase<=LOAD_WAIT;
    LOAD_WAIT:if(dma_done)begin
      if(dma_error)begin error<=1;done<=1;phase<=IDLE;end
      else phase<=RUN_START;
    end
    RUN_START:if(head_ready)phase<=RUN_WAIT;
    RUN_WAIT:if(head_done)phase<=SAVE_START;
    SAVE_START:if(dma_ready)phase<=SAVE_WAIT;
    SAVE_WAIT:if(dma_done)begin error<=dma_error;done<=1;phase<=IDLE;end
    default:begin end
   endcase
  end
 end
endmodule
