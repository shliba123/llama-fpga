`timescale 1ns/1ps
// Projected-input four-query/one-KV-head full attention layer before o_proj.
// kind0 Q[1024],1 K[256],2 V[256],3 gate[1024],4 Q effective gamma[256],
// 5 K effective gamma[256],6 cos[64],7 sin[64]. Gamma=1+original weight.
module QwenFullAttentionLayer4 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic [CONTEXT_BITS-1:0] token_index,
 input logic [39:0] key_base,value_base,
 input logic param_valid,output logic param_ready,input logic [2:0] param_kind,
 input logic [9:0] param_index,input logic [31:0] param_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [9:0] out_index,
 output logic done,error,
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
 typedef enum logic [2:0] {IDLE,PREP_START,FEED_READ,FEED_SEND,PREP_WAIT,CACHE_START,CACHE_WAIT} phase_t;
 phase_t phase;logic [2:0] head;logic [7:0] dimension;logic [31:0] vector_data,gamma_data;
 logic [CONTEXT_BITS-1:0] position;logic [39:0] kb,vb;
 (* ram_style="block" *)logic [31:0] query[0:1023],key[0:255],qgamma[0:255],kgamma[0:255];
 wire prep_ready,coeff_ready,prep_in_ready,prep_valid,prep_done;wire [7:0] prep_index;wire [31:0] prep_data;
 wire cache_ready,query_ready,gate_ready,kv_ready,cache_done,cache_error;
 assign start_ready=phase==IDLE && prep_ready && cache_ready && !reset;
 assign param_ready=phase==IDLE && !start && !reset && (param_kind==2 ? kv_ready : param_kind==3 ? gate_ready : param_kind>=6 ? coeff_ready : 1'b1);
 QwenQkPrepareFp32 prepare(.clk(clk),.reset(reset),.start(phase==PREP_START),.start_ready(prep_ready),
  .coeff_valid(param_valid && param_ready && param_kind>=6),.coeff_ready(coeff_ready),.coeff_sine(param_kind==7),.coeff_index(param_index[5:0]),.coeff_data(param_data),
  .in_valid(phase==FEED_SEND),.in_ready(prep_in_ready),.in_data(vector_data),.in_gamma(gamma_data),
  .out_valid(prep_valid),.out_ready(head==4 ? kv_ready : query_ready),.out_index(prep_index),.out_data(prep_data),.done(prep_done));
 QwenFullAttentionCached4 #(.CONTEXT_BITS(CONTEXT_BITS)) cache_core(.clk(clk),.reset(reset),.start(phase==CACHE_START),.start_ready(cache_ready),.token_index(position),.key_base(kb),.value_base(vb),
  .query_valid(prep_valid && head!=4),.query_ready(query_ready),.query_head(head[1:0]),.query_index(prep_index),.query_data(prep_data),
  .gate_valid(param_valid && param_ready && param_kind==3),.gate_ready(gate_ready),.gate_index(param_index),.gate_data(param_data),
  .kv_valid(head==4 && prep_valid || param_valid && param_ready && param_kind==2),.kv_ready(kv_ready),
  .kv_value(phase==IDLE),.kv_index(phase==IDLE ? param_index[7:0] : prep_index),.kv_data(phase==IDLE ? param_data : prep_data),
  .out_valid(out_valid),.out_ready(out_ready),.out_data(out_data),.out_index(out_index),.done(cache_done),.error(cache_error),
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
 always_ff @(posedge clk)begin
  if(param_valid && param_ready)case(param_kind)
   0:query[param_index]<=param_data;
   1:key[param_index[7:0]]<=param_data;
   4:qgamma[param_index[7:0]]<=param_data;
   5:kgamma[param_index[7:0]]<=param_data;
   default:begin end
  endcase
  if(phase==FEED_READ)begin
   vector_data<=head==4 ? key[dimension] : query[{head[1:0],dimension}];
   gamma_data<=head==4 ? kgamma[dimension] : qgamma[dimension];
  end
  if(reset)begin phase<=IDLE;head<=0;dimension<=0;position<=0;kb<=0;vb<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin position<=token_index;kb<=key_base;vb<=value_base;head<=0;error<=0;phase<=PREP_START;end
    PREP_START:if(prep_ready)begin dimension<=0;phase<=FEED_READ;end
    FEED_READ:phase<=FEED_SEND;
    FEED_SEND:if(prep_in_ready)begin if(dimension==255)phase<=PREP_WAIT;else begin dimension<=dimension+1'b1;phase<=FEED_READ;end end
    PREP_WAIT:if(prep_done)begin if(head==4)phase<=CACHE_START;else begin head<=head+1'b1;phase<=PREP_START;end end
    CACHE_START:if(cache_ready)phase<=CACHE_WAIT;
    CACHE_WAIT:if(cache_done)begin error<=cache_error;done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
