`timescale 1ns/1ps
// Host ABI in QwenHostControl; two logical128-bit DDR banks, common200MHz.
module QwenComputeHost #(parameter INT4=0,parameter HOST_DMA=0,parameter HEAD_ROWS=124160)(
 input logic clk,reset,
 input logic s_awvalid,output logic s_awready,input logic [12:0] s_awaddr,
 input logic s_wvalid,output logic s_wready,input logic [31:0] s_wdata,input logic [3:0] s_wstrb,
 output logic s_bvalid,input logic s_bready,output logic [1:0] s_bresp,
 input logic s_arvalid,output logic s_arready,input logic [12:0] s_araddr,
 output logic s_rvalid,input logic s_rready,output logic [31:0] s_rdata,output logic [1:0] s_rresp,
 output logic [1:0] arvalid,
 input logic [1:0] arready,
 output logic [79:0] araddr,
 output logic [15:0] arlen,
 output logic [5:0] arsize,
 output logic [3:0] arburst,
 input logic [1:0] rvalid,
 output logic [1:0] rready,
 input logic [255:0] rdata,
 input logic [1:0] rlast,
 input logic [3:0] rresp,
 output logic [1:0] awvalid,
 input logic [1:0] awready,
 output logic [79:0] awaddr,
 output logic [15:0] awlen,
 output logic [5:0] awsize,
 output logic [3:0] awburst,
 output logic [1:0] wvalid,
 input logic [1:0] wready,
 output logic [255:0] wdata,
 output logic [31:0] wstrb,
 output logic [1:0] wlast,
 input logic [1:0] bvalid,
 output logic [1:0] bready,
 input logic [3:0] bresp
,
 output logic [1:0] x_arvalid,
 input logic [1:0] x_arready,
 output logic [79:0] x_araddr,
 output logic [15:0] x_arlen,
 output logic [5:0] x_arsize,
 output logic [3:0] x_arburst,
 input logic [1:0] x_rvalid,
 output logic [1:0] x_rready,
 input logic [255:0] x_rdata,
 input logic [1:0] x_rlast,
 input logic [3:0] x_rresp,
 output logic p_arvalid,
 input logic p_arready,
 output logic [39:0] p_araddr,
 output logic [7:0] p_arlen,
 output logic [2:0] p_arsize,
 output logic [1:0] p_arburst,
 input logic p_rvalid,
 output logic p_rready,
 input logic [127:0] p_rdata,
 input logic p_rlast,
 input logic [1:0] p_rresp
);
wire [1:0] d_x_arvalid;
wire [1:0] d_x_arready;
wire [79:0] d_x_araddr;
wire [15:0] d_x_arlen;
wire [5:0] d_x_arsize;
wire [3:0] d_x_arburst;
wire [1:0] d_x_rvalid;
wire [1:0] d_x_rready;
wire [255:0] d_x_rdata;
wire [1:0] d_x_rlast;
wire [3:0] d_x_rresp;
wire [1:0] h_x_arvalid;
wire [1:0] h_x_arready;
wire [79:0] h_x_araddr;
wire [15:0] h_x_arlen;
wire [5:0] h_x_arsize;
wire [3:0] h_x_arburst;
wire [1:0] h_x_rvalid;
wire [1:0] h_x_rready;
wire [255:0] h_x_rdata;
wire [1:0] h_x_rlast;
wire [3:0] h_x_rresp;
wire [95:0] decoder_detail;
 logic [31:0] interface_detail;
 logic [127:0] diagnostic_pipe;
 wire [2047:0] cfg;wire start,busy,sv,sr;wire [1:0] sk;wire [19:0] si;wire [31:0] sd;
 wire head=cfg[0];wire dr,dd,de,hr,hd,he,dvr,dnr,dpr,hvr,hgr;
 wire dov,hov;wire [9:0] doi;wire [31:0] dod,hol;wire [17:0] hot;
 wire dma_mode=HOST_DMA && INT4 && cfg[3];
 wire dma_selected=dma_mode && busy;
 wire cv,cr,dsv,dsr,dma_ready,dma_done,dma_error;wire [1:0] ck,dsk;wire [19:0] ci,dsi;wire [31:0] cd,dsd;
 assign sv=dma_selected ? dsv : cv;assign sk=dma_selected ? dsk : ck;
 assign si=dma_selected ? dsi : ci;assign sd=dma_selected ? dsd : cd;
 assign cr=!dma_selected && sr;assign dsr=dma_selected && sr;
 generate if(HOST_DMA && INT4)begin:host_dma
 QwenHostStreamDma loader(.clk(clk),.reset(reset),.start(start && dma_mode),.start_ready(dma_ready),
  .base_address(cfg[1408+:40]),.word_count(cfg[1472+:17]),.destination_kind(cfg[1524+:2]),.destination_index(cfg[1504+:20]),
  .out_valid(dsv),.out_ready(dsr),.out_kind(dsk),.out_index(dsi),.out_data(dsd),.done(dma_done),.error(dma_error),
  .arvalid(p_arvalid),.arready(p_arready),.araddr(p_araddr),.arlen(p_arlen),.arsize(p_arsize),.arburst(p_arburst),.rvalid(p_rvalid),.rready(p_rready),.rdata(p_rdata),.rlast(p_rlast),.rresp(p_rresp));
 end else begin:no_host_dma
 assign dma_ready=1;assign dma_done=0;assign dma_error=0;assign dsv=0;assign dsk=0;assign dsi=0;assign dsd=0;
 assign p_arvalid='0;
 assign p_araddr='0;
 assign p_arlen='0;
 assign p_arsize='0;
 assign p_arburst='0;
 assign p_rready='0;
 end endgenerate
 QwenHostControl #(.IDENTITY(INT4 ? (HOST_DMA ? 32'h51333533 : 32'h51333502) : 32'h51333501)) control(.clk(clk),.reset(reset),
.awvalid(s_awvalid),.awready(s_awready),.awaddr(s_awaddr),.wvalid(s_wvalid),.wready(s_wready),.wdata(s_wdata),.wstrb(s_wstrb),.bvalid(s_bvalid),.bready(s_bready),.bresp(s_bresp),.arvalid(s_arvalid),.arready(s_arready),.araddr(s_araddr),.rvalid(s_rvalid),.rready(s_rready),.rdata(s_rdata),.rresp(s_rresp),
 .diagnostic(diagnostic_pipe),.configuration(cfg),.start(start),.busy(busy),.engine_ready(dma_mode ? (dma_ready && dr && hr) : head ? hr : dr),
 .engine_done(dma_mode ? dma_done : head ? hd : dd),.engine_error(dma_mode ? dma_error : head ? he : de),
 .stream_valid(cv),.stream_ready(cr),.stream_kind(ck),.stream_index(ci),.stream_data(cd),
 .result_valid(dov && !head && !dma_mode),.result_index(doi),.result_data(dod),
 .token_valid(hov && head && !dma_mode),.token(hot),.logit(hol));
 assign sr=sk==0 ? (head ? hvr : dvr) : sk==1 ? dnr : sk==2 ? dpr : hgr;
 wire [1:0] d_arvalid;
 wire [1:0] h_arvalid;
 assign arvalid=head ? h_arvalid : d_arvalid;
 wire [1:0] d_arready;
 wire [1:0] h_arready;
 assign d_arready=!head ? arready : '0;
 assign h_arready=head ? arready : '0;
 wire [79:0] d_araddr;
 wire [79:0] h_araddr;
 assign araddr=head ? h_araddr : d_araddr;
 wire [15:0] d_arlen;
 wire [15:0] h_arlen;
 assign arlen=head ? h_arlen : d_arlen;
 wire [5:0] d_arsize;
 wire [5:0] h_arsize;
 assign arsize=head ? h_arsize : d_arsize;
 wire [3:0] d_arburst;
 wire [3:0] h_arburst;
 assign arburst=head ? h_arburst : d_arburst;
 wire [1:0] d_rvalid;
 wire [1:0] h_rvalid;
 assign d_rvalid=!head ? rvalid : '0;
 assign h_rvalid=head ? rvalid : '0;
 wire [1:0] d_rready;
 wire [1:0] h_rready;
 assign rready=head ? h_rready : d_rready;
 wire [255:0] d_rdata;
 wire [255:0] h_rdata;
 assign d_rdata=!head ? rdata : '0;
 assign h_rdata=head ? rdata : '0;
 wire [1:0] d_rlast;
 wire [1:0] h_rlast;
 assign d_rlast=!head ? rlast : '0;
 assign h_rlast=head ? rlast : '0;
 wire [3:0] d_rresp;
 wire [3:0] h_rresp;
 assign d_rresp=!head ? rresp : '0;
 assign h_rresp=head ? rresp : '0;
 wire [1:0] d_awvalid;
 assign awvalid=head ? '0 : d_awvalid;
 wire [1:0] d_awready;
 assign d_awready=!head ? awready : '0;
 wire [79:0] d_awaddr;
 assign awaddr=head ? '0 : d_awaddr;
 wire [15:0] d_awlen;
 assign awlen=head ? '0 : d_awlen;
 wire [5:0] d_awsize;
 assign awsize=head ? '0 : d_awsize;
 wire [3:0] d_awburst;
 assign awburst=head ? '0 : d_awburst;
 wire [1:0] d_wvalid;
 assign wvalid=head ? '0 : d_wvalid;
 wire [1:0] d_wready;
 assign d_wready=!head ? wready : '0;
 wire [255:0] d_wdata;
 assign wdata=head ? '0 : d_wdata;
 wire [31:0] d_wstrb;
 assign wstrb=head ? '0 : d_wstrb;
 wire [1:0] d_wlast;
 assign wlast=head ? '0 : d_wlast;
 wire [1:0] d_bvalid;
 assign d_bvalid=!head ? bvalid : '0;
 wire [1:0] d_bready;
 assign bready=head ? '0 : d_bready;
 wire [3:0] d_bresp;
 assign d_bresp=!head ? bresp : '0;
QwenDecoderLayerPair #(.INT4(INT4)) decoder(.x_arvalid(d_x_arvalid),.x_arready(d_x_arready),.x_araddr(d_x_araddr),.x_arlen(d_x_arlen),.x_arsize(d_x_arsize),.x_arburst(d_x_arburst),.x_rvalid(d_x_rvalid),.x_rready(d_x_rready),.x_rdata(d_x_rdata),.x_rlast(d_x_rlast),.x_rresp(d_x_rresp),.clk(clk),.reset(reset),.start(start && !head && !dma_mode),.start_ready(dr),.layer_full(cfg[1]),.clear_state(cfg[2]),.token_index(cfg[17:8]),
 .projection0_base({cfg[224+:8],cfg[192+:32],cfg[160+:8],cfg[128+:32]}),
 .projection1_base({cfg[352+:8],cfg[320+:32],cfg[288+:8],cfg[256+:32]}),
 .projection2_base({cfg[480+:8],cfg[448+:32],cfg[416+:8],cfg[384+:32]}),
 .projection3_base({cfg[608+:8],cfg[576+:32],cfg[544+:8],cfg[512+:32]}),
 .projection_out_base({cfg[736+:8],cfg[704+:32],cfg[672+:8],cfg[640+:32]}),
 .state0_base({cfg[864+:8],cfg[832+:32],cfg[800+:8],cfg[768+:32]}),
 .state1_base({cfg[992+:8],cfg[960+:32],cfg[928+:8],cfg[896+:32]}),
 .mlp_gate_base({cfg[1120+:8],cfg[1088+:32],cfg[1056+:8],cfg[1024+:32]}),
 .mlp_up_base({cfg[1248+:8],cfg[1216+:32],cfg[1184+:8],cfg[1152+:32]}),
 .mlp_down_base({cfg[1376+:8],cfg[1344+:32],cfg[1312+:8],cfg[1280+:32]}),
 .vector_valid(sv && sk==0 && !head),.vector_ready(dvr),.vector_index(si[9:0]),.vector_data(sd),
 .norm_valid(sv && sk==1),.norm_ready(dnr),.norm_post(si[10]),.norm_index(si[9:0]),.norm_data(sd),
 .param_valid(sv && sk==2),.param_ready(dpr),.param_core(si[19]),.param_kind(si[18:16]),.param_index(si[14:0]),.param_data(sd),
 .out_valid(dov),.out_ready(1'b1),.out_index(doi),.out_data(dod),.done(dd),.error(de),.error_detail(decoder_detail),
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
QwenOutputHeadPair #(.INT4(INT4),.ROWS(HEAD_ROWS)) output_head(.x_arvalid(h_x_arvalid),.x_arready(h_x_arready),.x_araddr(h_x_araddr),.x_arlen(h_x_arlen),.x_arsize(h_x_arsize),.x_arburst(h_x_arburst),.x_rvalid(h_x_rvalid),.x_rready(h_x_rready),.x_rdata(h_x_rdata),.x_rlast(h_x_rlast),.x_rresp(h_x_rresp),.clk(clk),.reset(reset),.start(start && head && !dma_mode),.start_ready(hr),
 .weight_base({cfg[224+:8],cfg[192+:32],cfg[160+:8],cfg[128+:32]}),
 .vector_valid(sv && sk==0 && head),.vector_ready(hvr),.vector_index(si[9:0]),.vector_data(sd),
 .gamma_valid(sv && sk==3),.gamma_ready(hgr),.gamma_index(si[9:0]),.gamma_data(sd),
 .out_valid(hov),.out_ready(1'b1),.out_token(hot),.out_logit(hol),.done(hd),.error(he),
.arvalid(h_arvalid),
.arready(h_arready),
.araddr(h_araddr),
.arlen(h_arlen),
.arsize(h_arsize),
.arburst(h_arburst),
.rvalid(h_rvalid),
.rready(h_rready),
.rdata(h_rdata),
.rlast(h_rlast),
.rresp(h_rresp));

assign x_arvalid=head ? h_x_arvalid : d_x_arvalid;
assign h_x_arready=head ? x_arready : 0;
assign d_x_arready=!head ? x_arready : 0;
assign x_araddr=head ? h_x_araddr : d_x_araddr;
assign x_arlen=head ? h_x_arlen : d_x_arlen;
assign x_arsize=head ? h_x_arsize : d_x_arsize;
assign x_arburst=head ? h_x_arburst : d_x_arburst;
assign h_x_rvalid=head ? x_rvalid : 0;
assign d_x_rvalid=!head ? x_rvalid : 0;
assign x_rready=head ? h_x_rready : d_x_rready;
assign h_x_rdata=head ? x_rdata : 0;
assign d_x_rdata=!head ? x_rdata : 0;
assign h_x_rlast=head ? x_rlast : 0;
assign d_x_rlast=!head ? x_rlast : 0;
assign h_x_rresp=head ? x_rresp : 0;
assign d_x_rresp=!head ? x_rresp : 0;
 always_ff @(posedge clk) begin
  if(reset) begin interface_detail<=0;diagnostic_pipe<=0;end
  else begin
   diagnostic_pipe<={interface_detail,decoder_detail};
   if(rvalid[0] && rready[0] && rresp[1:0]!=0) interface_detail[0]<=1;
   if(rvalid[1] && rready[1] && rresp[3:2]!=0) interface_detail[1]<=1;
   if(x_rvalid[0] && x_rready[0] && x_rresp[1:0]!=0) interface_detail[2]<=1;
   if(x_rvalid[1] && x_rready[1] && x_rresp[3:2]!=0) interface_detail[3]<=1;
   if(p_rvalid && p_rready && p_rresp!=0) interface_detail[4]<=1;
   if(bvalid[0] && bready[0] && bresp[1:0]!=0) interface_detail[5]<=1;
   if(bvalid[1] && bready[1] && bresp[3:2]!=0) interface_detail[6]<=1;
  end
 end
endmodule
