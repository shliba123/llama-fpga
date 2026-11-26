`timescale 1ns/1ps
// Native4Q/1KV head with FP32 DDR cache and output sigmoid gate.
// Q/currentK already normalized+rotated. Load currentV without transformation.
// K/V arenas each reserve one vector per supported position. Projection and Q/K prepare are external.
module QwenFullAttentionCached4 #(parameter integer CONTEXT_BITS=10)(
 input logic clk,reset,start,output logic start_ready,input logic [CONTEXT_BITS-1:0] token_index,
 input logic [39:0] key_base,value_base,
 input logic query_valid,output logic query_ready,input logic [1:0] query_head,
 input logic [7:0] query_index,input logic [31:0] query_data,
 input logic gate_valid,output logic gate_ready,input logic [9:0] gate_index,input logic [31:0] gate_data,
 input logic kv_valid,output logic kv_ready,input logic kv_value,input logic [7:0] kv_index,input logic [31:0] kv_data,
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
 typedef enum logic [3:0] {IDLE,CHECK,UPLOAD_READ,UPLOAD_SEND,STORE_START,STORE_WAIT,CORE_START,KEY_START,KEY_WAIT,VALUE_START,VALUE_WAIT,CORE_WAIT} phase_t;
 phase_t phase;logic uploading_value,abort_core;logic [7:0] upload_index;logic [31:0] upload_data;
 logic [CONTEXT_BITS-1:0] position;logic [39:0] kb,vb;
 (* ram_style="block" *)logic [31:0] current_key[0:255],current_value[0:255];
 wire core_ready,core_query_ready,core_gate_ready,core_key_ready,core_value_ready,core_done;
 wire cache_ready,cache_load_ready,cache_valid,cache_done,cache_error;
 wire [31:0] cache_data;wire [CONTEXT_BITS-1:0] cache_token;wire [7:0] cache_index;
 localparam logic [40:0] CACHE_BYTES = 41'd1024 << CONTEXT_BITS;
 wire [40:0] key_end = {1'b0,kb} + CACHE_BYTES;
 wire [40:0] value_end = {1'b0,vb} + CACHE_BYTES;
 wire cache_store=phase==STORE_START || phase==STORE_WAIT;
 wire cache_start=phase==STORE_START || phase==KEY_START || phase==VALUE_START;
 wire reading_value=phase==VALUE_START || phase==VALUE_WAIT;
 wire [39:0] cache_base=cache_store ? (uploading_value ? vb : kb) : (reading_value ? vb : kb);
 assign start_ready=phase==IDLE && core_ready && cache_ready && !abort_core && !reset;
 assign query_ready=phase==IDLE && core_query_ready && !abort_core && !reset;
 assign gate_ready=phase==IDLE && core_gate_ready && !abort_core && !reset;
 assign kv_ready=phase==IDLE && !start && !reset;
 QwenFullAttentionGated4 #(.CONTEXT_BITS(CONTEXT_BITS)) core(.clk(clk),.reset(reset || abort_core),.start(phase==CORE_START),.start_ready(core_ready),.tokens_minus_one(position),
  .query_valid(query_valid && phase==IDLE),.query_ready(core_query_ready),.query_head(query_head),.query_index(query_index),.query_data(query_data),
  .gate_valid(gate_valid && phase==IDLE),.gate_ready(core_gate_ready),.gate_index(gate_index),.gate_data(gate_data),
  .key_valid(cache_valid && phase==KEY_WAIT),.key_ready(core_key_ready),.key_data(cache_data),
  .value_valid(cache_valid && phase==VALUE_WAIT),.value_ready(core_value_ready),.value_data(cache_data),
  .out_valid(out_valid),.out_ready(out_ready),.out_data(out_data),.out_index(out_index),.done(core_done));
 QwenKvCacheFp32 #(.CONTEXT_BITS(CONTEXT_BITS)) cache(.clk(clk),.reset(reset),.start(cache_start),.start_ready(cache_ready),.store(cache_store),.base_address(cache_base),.token_index(position),
  .load_valid(phase==UPLOAD_SEND),.load_ready(cache_load_ready),.load_index(upload_index),.load_data(upload_data),
  .out_valid(cache_valid),.out_ready(phase==KEY_WAIT ? core_key_ready : phase==VALUE_WAIT && core_value_ready),
  .out_data(cache_data),.out_token(cache_token),.out_index(cache_index),.done(cache_done),.error(cache_error),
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
  if(kv_valid && kv_ready)begin if(kv_value)current_value[kv_index]<=kv_data;else current_key[kv_index]<=kv_data;end
  if(phase==UPLOAD_READ)upload_data<=uploading_value ? current_value[upload_index] : current_key[upload_index];
  if(reset)begin phase<=IDLE;uploading_value<=0;abort_core<=0;upload_index<=0;position<=0;kb<=0;vb<=0;done<=0;error<=0;end
  else begin
   done<=0;abort_core<=0;
   case(phase)
    IDLE:if(start && start_ready)begin position<=token_index;kb<=key_base;vb<=value_base;error<=0;phase<=CHECK;end
    CHECK:if(kb[7:0]!=0 || vb[7:0]!=0 || key_end > (41'd1 << 40) || value_end > (41'd1 << 40) ||
      ({1'b0,kb} < value_end && {1'b0,vb} < key_end))begin error<=1;done<=1;phase<=IDLE;end
     else begin uploading_value<=0;upload_index<=0;phase<=UPLOAD_READ;end
    UPLOAD_READ:phase<=UPLOAD_SEND;
    UPLOAD_SEND:if(cache_load_ready)begin if(upload_index==255)phase<=STORE_START;else begin upload_index<=upload_index+1'b1;phase<=UPLOAD_READ;end end
    STORE_START:if(cache_ready)phase<=STORE_WAIT;
    STORE_WAIT:if(cache_done)begin
     if(cache_error)begin error<=1;done<=1;phase<=IDLE;end
     else if(uploading_value)phase<=CORE_START;
     else begin uploading_value<=1;upload_index<=0;phase<=UPLOAD_READ;end
    end
    CORE_START:if(core_ready)phase<=KEY_START;
    KEY_START:if(cache_ready)phase<=KEY_WAIT;
    KEY_WAIT:if(cache_done)begin
     if(cache_error)begin error<=1;done<=1;abort_core<=1;phase<=IDLE;end else phase<=VALUE_START;
    end
    VALUE_START:if(cache_ready)phase<=VALUE_WAIT;
    VALUE_WAIT:if(cache_done)begin
     if(cache_error)begin error<=1;done<=1;abort_core<=1;phase<=IDLE;end else phase<=CORE_WAIT;
    end
    CORE_WAIT:if(core_done)begin done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
