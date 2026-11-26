`timescale 1ns/1ps
// Original FP32 weights: normalizedinput→QKV/Z/A/B projections→linearattention
// with persistentDDRstate→out_proj partialsum. Two cores must reduce partials.
module QwenProjectedLinear8 #(parameter INT4=0)(
 input logic clk,reset,start,output logic start_ready,input logic clear_state,
 input logic [39:0] qkv_base,z_base,a_base,b_base,out_base,recurrent_base,convolution_base,
 input logic param_valid,output logic param_ready,input logic [2:0] param_kind,input logic [14:0] param_index,input logic [31:0] param_data,
 input logic vector_valid,output logic vector_ready,input logic [9:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,output logic [31:0] out_data,
 output logic [31:0] error_detail,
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
,
 output logic x_arvalid,
 input logic x_arready,
 output logic [39:0] x_araddr,
 output logic [7:0] x_arlen,
 output logic [2:0] x_arsize,
 output logic [1:0] x_arburst,
 input logic x_rvalid,
 output logic x_rready,
 input logic [127:0] x_rdata,
 input logic x_rlast,
 input logic [1:0] x_rresp
);
 typedef enum logic [2:0] {IDLE,PROJ_START,PROJ_RUN,ATTN_START,ATTN_RUN,LOAD_READ,LOAD_SEND} phase_t;
 phase_t phase;logic [2:0] projection;logic [39:0] bases[0:4],state_base,conv_base;logic saved_clear;
 logic [9:0] load_index;logic [31:0] vector_read;
 (* ram_style="block" *)logic [31:0] attention_vector[0:1023];
 wire dense_ready,dense_vector_ready,dense_valid,dense_done,dense_error;
 wire [16:0] dense_index;wire [31:0] dense_data;
 wire linear_ready,linear_param_ready,linear_valid,linear_done,linear_error;
 wire [9:0] linear_index;wire [31:0] linear_data;
 wire use_dense=phase==PROJ_START || phase==PROJ_RUN;
 wire use_linear=phase==ATTN_START || phase==ATTN_RUN;
 assign start_ready=phase==IDLE && dense_ready && linear_ready && !reset;
 assign param_ready=phase==IDLE && linear_param_ready && !start && !reset;
 assign vector_ready=phase==IDLE && dense_vector_ready && !start && !reset;
 assign out_valid=phase==PROJ_RUN && projection==4 && dense_valid;
 assign out_data=dense_data;assign out_index=dense_index[9:0];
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
 assign arvalid=use_linear ? c_arvalid : use_dense ? d_arvalid : '0;
 assign c_arready=use_linear && arready;assign d_arready=use_dense && arready;
 assign araddr=use_linear ? c_araddr : use_dense ? d_araddr : '0;
 assign arlen=use_linear ? c_arlen : use_dense ? d_arlen : '0;
 assign arsize=use_linear ? c_arsize : use_dense ? d_arsize : '0;
 assign arburst=use_linear ? c_arburst : use_dense ? d_arburst : '0;
 assign c_rvalid=use_linear && rvalid;assign d_rvalid=use_dense && rvalid;
 assign rready=use_linear ? c_rready : use_dense ? d_rready : '0;
 assign c_rdata=rdata;assign d_rdata=rdata;
 assign c_rlast=rlast;assign d_rlast=rlast;
 assign c_rresp=rresp;assign d_rresp=rresp;
 assign awvalid=use_linear ? c_awvalid : use_dense ? d_awvalid : '0;
 assign c_awready=use_linear && awready;assign d_awready=use_dense && awready;
 assign awaddr=use_linear ? c_awaddr : use_dense ? d_awaddr : '0;
 assign awlen=use_linear ? c_awlen : use_dense ? d_awlen : '0;
 assign awsize=use_linear ? c_awsize : use_dense ? d_awsize : '0;
 assign awburst=use_linear ? c_awburst : use_dense ? d_awburst : '0;
 assign wvalid=use_linear ? c_wvalid : use_dense ? d_wvalid : '0;
 assign c_wready=use_linear && wready;assign d_wready=use_dense && wready;
 assign wdata=use_linear ? c_wdata : use_dense ? d_wdata : '0;
 assign wstrb=use_linear ? c_wstrb : use_dense ? d_wstrb : '0;
 assign wlast=use_linear ? c_wlast : use_dense ? d_wlast : '0;
 assign c_bvalid=use_linear && bvalid;assign d_bvalid=use_dense && bvalid;
 assign bready=use_linear ? c_bready : use_dense ? d_bready : '0;
 assign c_bresp=bresp;assign d_bresp=bresp;
 assign d_awvalid='0;
 assign d_awaddr='0;
 assign d_awlen='0;
 assign d_awsize='0;
 assign d_awburst='0;
 assign d_wvalid='0;
 assign d_wdata='0;
 assign d_wstrb='0;
 assign d_wlast='0;
 assign d_bready='0;
 wire [31:0] dense_detail;
 QwenDenseSelect #(.INT4(INT4)) dense(.x_arvalid(x_arvalid),.x_arready(x_arready),.x_araddr(x_araddr),.x_arlen(x_arlen),.x_arsize(x_arsize),.x_arburst(x_arburst),.x_rvalid(x_rvalid),.x_rready(x_rready),.x_rdata(x_rdata),.x_rlast(x_rlast),.x_rresp(x_rresp),.clk(clk),.reset(reset),.start(phase==PROJ_START),.start_ready(dense_ready),.base_address(bases[projection]),
  .columns_minus_one(10'd255),.rows_minus_one(projection==0 ? 17'd3071 : projection==2 || projection==3 ? 17'd7 : 17'd1023),
  .vector_valid(phase==LOAD_SEND || vector_valid && phase==IDLE && !start),.vector_ready(dense_vector_ready),
  .vector_index(phase==IDLE ? {2'd0,vector_index} : {2'd0,load_index}),.vector_data(phase==IDLE ? vector_data : vector_read),
  .out_valid(dense_valid),.out_ready(phase==PROJ_RUN && (projection==4 ? out_ready : linear_param_ready)),.out_index(dense_index),.out_data(dense_data),.done(dense_done),.error(dense_error),.error_detail(dense_detail),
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
 .rresp(d_rresp));
 QwenLinearLayer8 #(.DELTA_LANES(INT4 ? 4 : 1)) linear_core(.clk(clk),.reset(reset),.start(phase==ATTN_START),.start_ready(linear_ready),.clear_state(saved_clear),.base_address(state_base),.convolution_address(conv_base),
  .param_valid(phase==IDLE ? param_valid && !start : phase==PROJ_RUN && projection!=4 && dense_valid),.param_ready(linear_param_ready),
  .param_kind(phase==IDLE ? param_kind : projection),.param_index(phase==IDLE ? param_index : dense_index[14:0]),.param_data(phase==IDLE ? param_data : dense_data),
  .out_valid(linear_valid),.out_ready(phase==ATTN_RUN),.out_index(linear_index),.out_data(linear_data),.done(linear_done),.error(linear_error),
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
 always_ff @(posedge clk)begin
  if(phase==ATTN_RUN && linear_valid)attention_vector[linear_index]<=linear_data;
  if(phase==LOAD_READ)vector_read<=attention_vector[load_index];
  if(reset)begin phase<=IDLE;projection<=0;state_base<=0;conv_base<=0;saved_clear<=0;load_index<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE:if(start && start_ready)begin
     bases[0]<=qkv_base;bases[1]<=z_base;bases[2]<=a_base;bases[3]<=b_base;bases[4]<=out_base;
     state_base<=recurrent_base;conv_base<=convolution_base;saved_clear<=clear_state;projection<=0;error<=0;phase<=PROJ_START;
    end
    PROJ_START:if(dense_ready)phase<=PROJ_RUN;
    PROJ_RUN:if(dense_done)begin
     if(dense_error)begin error<=1;done<=1;phase<=IDLE;end
     else if(projection==4)begin done<=1;phase<=IDLE;end
     else if(projection==3)phase<=ATTN_START;
     else begin projection<=projection+1'b1;phase<=PROJ_START;end
    end
    ATTN_START:if(linear_ready)phase<=ATTN_RUN;
    ATTN_RUN:if(linear_done)begin if(linear_error)begin error<=1;done<=1;phase<=IDLE;end else begin load_index<=0;phase<=LOAD_READ;end end
    LOAD_READ:phase<=LOAD_SEND;
    LOAD_SEND:if(dense_vector_ready)begin if(load_index==1023)begin projection<=4;phase<=PROJ_START;end else begin load_index<=load_index+1'b1;phase<=LOAD_READ;end end
    default:phase<=IDLE;
   endcase
  end
 end
 always_ff @(posedge clk) begin
  if(reset) error_detail<=0;
  else begin
   error_detail<=error_detail|dense_detail;
   if(phase==PROJ_RUN && dense_done && dense_error && !error_detail[10]) begin
    error_detail[10]<=1;error_detail[13:11]<=projection;
   end
   if(phase==ATTN_RUN && linear_done && linear_error) error_detail[9]<=1;
  end
 end
endmodule
