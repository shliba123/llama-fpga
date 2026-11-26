`timescale 1ns/1ps
// Eight-head layer transaction: restore convolution, run recurrent core, save
// convolution. Output is provisional until done&&!error. Any AXI failure
// requires sequence invalidation/reload: writes are not transaction-atomic.
module QwenLinearLayer8 #(parameter DELTA_LANES=1)(
 input logic clk,reset,start,output logic start_ready,input logic clear_state,
 input logic [39:0] base_address,convolution_address,
 input logic param_valid,output logic param_ready,input logic [2:0] param_kind,
 input logic [14:0] param_index,input logic [31:0] param_data,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,output logic [31:0] out_data,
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
 typedef enum logic [2:0] {IDLE,LOAD_START,LOAD_WAIT,CORE_START,CORE_WAIT,SAVE_START,SAVE_WAIT} phase_t;
 phase_t phase;logic saved_clear;logic [39:0] recurrent_base,conv_base;
 wire core_ready,core_param_ready,core_done,core_error,dma_ready,dma_done,dma_error;
 wire context_valid,context_ready;wire [11:0] context_write_index,context_read_index;wire [127:0] context_write_data,context_read_data;
 wire use_core=phase==CORE_START || phase==CORE_WAIT;
 wire use_dma=phase==LOAD_START || phase==LOAD_WAIT || phase==SAVE_START || phase==SAVE_WAIT;
 assign start_ready=phase==IDLE && core_ready && dma_ready && !reset;
 assign param_ready=phase==IDLE && core_param_ready && !reset;
 wire  c_arvalid,d_arvalid;
 wire  c_arready,d_arready;
 wire [39:0] c_araddr,d_araddr;
 wire [7:0] c_arlen,d_arlen;
 wire [2:0] c_arsize,d_arsize;
 wire [1:0] c_arburst,d_arburst;
 wire  c_rvalid,d_rvalid;
 wire  c_rready,d_rready;
 wire [127:0] c_rdata,d_rdata;
 wire  c_rlast,d_rlast;
 wire [1:0] c_rresp,d_rresp;
 wire  c_awvalid,d_awvalid;
 wire  c_awready,d_awready;
 wire [39:0] c_awaddr,d_awaddr;
 wire [7:0] c_awlen,d_awlen;
 wire [2:0] c_awsize,d_awsize;
 wire [1:0] c_awburst,d_awburst;
 wire  c_wvalid,d_wvalid;
 wire  c_wready,d_wready;
 wire [127:0] c_wdata,d_wdata;
 wire [15:0] c_wstrb,d_wstrb;
 wire  c_wlast,d_wlast;
 wire  c_bvalid,d_bvalid;
 wire  c_bready,d_bready;
 wire [1:0] c_bresp,d_bresp;
 assign arvalid=use_core ? c_arvalid : use_dma ? d_arvalid : '0;
 assign c_arready=use_core && arready;assign d_arready=use_dma && arready;
 assign araddr=use_core ? c_araddr : use_dma ? d_araddr : '0;
 assign arlen=use_core ? c_arlen : use_dma ? d_arlen : '0;
 assign arsize=use_core ? c_arsize : use_dma ? d_arsize : '0;
 assign arburst=use_core ? c_arburst : use_dma ? d_arburst : '0;
 assign c_rvalid=use_core && rvalid;assign d_rvalid=use_dma && rvalid;
 assign rready=use_core ? c_rready : use_dma ? d_rready : '0;
 assign c_rdata=rdata;assign d_rdata=rdata;
 assign c_rlast=rlast;assign d_rlast=rlast;
 assign c_rresp=rresp;assign d_rresp=rresp;
 assign awvalid=use_core ? c_awvalid : use_dma ? d_awvalid : '0;
 assign c_awready=use_core && awready;assign d_awready=use_dma && awready;
 assign awaddr=use_core ? c_awaddr : use_dma ? d_awaddr : '0;
 assign awlen=use_core ? c_awlen : use_dma ? d_awlen : '0;
 assign awsize=use_core ? c_awsize : use_dma ? d_awsize : '0;
 assign awburst=use_core ? c_awburst : use_dma ? d_awburst : '0;
 assign wvalid=use_core ? c_wvalid : use_dma ? d_wvalid : '0;
 assign c_wready=use_core && wready;assign d_wready=use_dma && wready;
 assign wdata=use_core ? c_wdata : use_dma ? d_wdata : '0;
 assign wstrb=use_core ? c_wstrb : use_dma ? d_wstrb : '0;
 assign wlast=use_core ? c_wlast : use_dma ? d_wlast : '0;
 assign c_bvalid=use_core && bvalid;assign d_bvalid=use_dma && bvalid;
 assign bready=use_core ? c_bready : use_dma ? d_bready : '0;
 assign c_bresp=bresp;assign d_bresp=bresp;
 QwenLinearAttentionCore #(.HEADS(8),.DELTA_LANES(DELTA_LANES)) core(.clk(clk),.reset(reset),
 .start(phase==CORE_START),.start_ready(core_ready),.clear_state(saved_clear),.base_address(recurrent_base),
 .param_valid(param_valid && phase==IDLE),.param_ready(core_param_ready),.param_kind(param_kind),.param_index(param_index),.param_data(param_data),
 .context_write_valid(context_valid),.context_write_ready(context_ready),.context_write_index({1'b0,context_write_index}),.context_write_data(context_write_data),
 .context_read_index({1'b0,context_read_index}),.context_read_data(context_read_data),
 .out_valid(out_valid),.out_ready(out_ready),.out_index(out_index),.out_data(out_data),.done(core_done),.error(core_error),
 .arvalid(c_arvalid),
 .arready(c_arready),
 .araddr(c_araddr),
 .arlen(c_arlen),
 .arsize(c_arsize),
 .arburst(c_arburst),
 .rvalid(c_rvalid),
 .rready(c_rready),
 .rdata(c_rdata),
 .rlast(c_rlast),
 .rresp(c_rresp),
 .awvalid(c_awvalid),
 .awready(c_awready),
 .awaddr(c_awaddr),
 .awlen(c_awlen),
 .awsize(c_awsize),
 .awburst(c_awburst),
 .wvalid(c_wvalid),
 .wready(c_wready),
 .wdata(c_wdata),
 .wstrb(c_wstrb),
 .wlast(c_wlast),
 .bvalid(c_bvalid),
 .bready(c_bready),
 .bresp(c_bresp));
 QwenStateDmaWide #(.BURSTS(192)) context_dma(.clk(clk),.reset(reset),
 .start(phase==LOAD_START || phase==SAVE_START),.start_ready(dma_ready),.store(phase==SAVE_START),.base_address(conv_base),.done(dma_done),.error(dma_error),
 .local_write_valid(context_valid),.local_write_ready(context_ready),.local_write_index(context_write_index),.local_write_data(context_write_data),
 .local_read_index(context_read_index),.local_read_data(context_read_data),
 .arvalid(d_arvalid),
 .arready(d_arready),
 .araddr(d_araddr),
 .arlen(d_arlen),
 .arsize(d_arsize),
 .arburst(d_arburst),
 .rvalid(d_rvalid),
 .rready(d_rready),
 .rdata(d_rdata),
 .rlast(d_rlast),
 .rresp(d_rresp),
 .awvalid(d_awvalid),
 .awready(d_awready),
 .awaddr(d_awaddr),
 .awlen(d_awlen),
 .awsize(d_awsize),
 .awburst(d_awburst),
 .wvalid(d_wvalid),
 .wready(d_wready),
 .wdata(d_wdata),
 .wstrb(d_wstrb),
 .wlast(d_wlast),
 .bvalid(d_bvalid),
 .bready(d_bready),
 .bresp(d_bresp));
 always_ff @(posedge clk)begin
  if(reset)begin phase<=IDLE;saved_clear<=0;recurrent_base<=0;conv_base<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin
     error<=0;saved_clear<=clear_state;recurrent_base<=base_address;conv_base<=convolution_address;
     if(base_address[15:0]!=0 || convolution_address[7:0]!=0 || base_address>40'hfffff80000 || convolution_address>40'hffffff4000 ||
       (base_address<convolution_address+40'hc000 && convolution_address<base_address+40'h80000))begin error<=1;done<=1;end
     else phase<=clear_state ? CORE_START : LOAD_START;
    end
    LOAD_START:if(dma_ready)phase<=LOAD_WAIT;
    LOAD_WAIT:if(dma_done)begin if(dma_error)begin error<=1;done<=1;phase<=IDLE;end else phase<=CORE_START;end
    CORE_START:if(core_ready)phase<=CORE_WAIT;
    CORE_WAIT:if(core_done)begin if(core_error)begin error<=1;done<=1;phase<=IDLE;end else phase<=SAVE_START;end
    SAVE_START:if(dma_ready)phase<=SAVE_WAIT;
    SAVE_WAIT:if(dma_done)begin error<=dma_error;done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
