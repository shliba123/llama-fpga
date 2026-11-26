`timescale 1ns/1ps
// One original-FP32 decoder layer with two native head/MLP shards and two AXI
// banks. Host reloads layer constants/bases and rawhidden; state persists inDDR.
// Completion validates the1024outputvector; output before error is provisional.
module QwenDecoderLayerPair #(parameter INT4=0)(
 input logic clk,reset,start,output logic start_ready,input logic layer_full,clear_state,input logic [9:0] token_index,
 input logic [79:0] projection0_base,
 input logic [79:0] projection1_base,
 input logic [79:0] projection2_base,
 input logic [79:0] projection3_base,
 input logic [79:0] projection_out_base,
 input logic [79:0] state0_base,
 input logic [79:0] state1_base,
 input logic [79:0] mlp_gate_base,
 input logic [79:0] mlp_up_base,
 input logic [79:0] mlp_down_base,
 input logic vector_valid,output logic vector_ready,input logic [9:0] vector_index,input logic [31:0] vector_data,
 input logic norm_valid,output logic norm_ready,input logic norm_post,input logic [9:0] norm_index,input logic [31:0] norm_data,
 input logic param_valid,output logic param_ready,input logic param_core,input logic [2:0] param_kind,input logic [14:0] param_index,input logic [31:0] param_data,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,output logic [31:0] out_data,output logic done,error,output logic [95:0] error_detail,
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
 input logic [3:0] x_rresp
);
wire [1:0] l_x_arvalid;
wire [1:0] l_x_arready;
wire [79:0] l_x_araddr;
wire [15:0] l_x_arlen;
wire [5:0] l_x_arsize;
wire [3:0] l_x_arburst;
wire [1:0] l_x_rvalid;
wire [1:0] l_x_rready;
wire [255:0] l_x_rdata;
wire [1:0] l_x_rlast;
wire [3:0] l_x_rresp;
wire [1:0] f_x_arvalid;
wire [1:0] f_x_arready;
wire [79:0] f_x_araddr;
wire [15:0] f_x_arlen;
wire [5:0] f_x_arsize;
wire [3:0] f_x_arburst;
wire [1:0] f_x_rvalid;
wire [1:0] f_x_rready;
wire [255:0] f_x_rdata;
wire [1:0] f_x_rlast;
wire [3:0] f_x_rresp;
wire [1:0] m_x_arvalid;
wire [1:0] m_x_arready;
wire [79:0] m_x_araddr;
wire [15:0] m_x_arlen;
wire [5:0] m_x_arsize;
wire [3:0] m_x_arburst;
wire [1:0] m_x_rvalid;
wire [1:0] m_x_rready;
wire [255:0] m_x_rdata;
wire [1:0] m_x_rlast;
wire [3:0] m_x_rresp;
 typedef enum logic [3:0] {IDLE,NORM_START,NORM_READ,NORM_SEND,NORM_DRAIN,ATTN_START,REDUCE_READ,REDUCE_SEND,REDUCE_WAIT,MLP_START,ERROR_DRAIN,ATTN_ARM,MLP_ARM} phase_t;
 phase_t phase;logic saved_full,saved_clear,post_norm,mlp_stage,engine_running,reset_reduce;
 logic [9:0] position,feed_index,join_index;logic [10:0] result_count;logic [1:0] finished;
 logic [79:0] bases[0:9];
 (* ram_style="block" *)logic [31:0] hidden[0:1023],pre_gamma[0:1023],post_gamma[0:1023];
 logic [31:0] hidden_read,norm_gamma;
 wire hidden_external_write=vector_valid && vector_ready;
 wire hidden_reduce_write=result_phase && reduce_valid && reduce_output_ready && !error;
 wire hidden_write=hidden_external_write || hidden_reduce_write;
 wire [9:0] hidden_write_index=hidden_external_write ? vector_index : reduce_index;
 wire [31:0] hidden_write_data=hidden_external_write ? vector_data : reduce_data;
 wire n_ready,n_input_ready,n_valid,n_done;wire [9:0] n_index;wire [31:0] n_data;
 wire reduce_ready,reduce_valid;wire [9:0] reduce_index;wire [31:0] reduce_data;
 wire [1:0] l_ready,f_ready,m_ready,l_vector_ready,f_vector_ready,m_vector_ready,l_param_ready,f_param_ready;
 wire [31:0] linear_detail[0:1];
 wire [1:0] l_valid,f_valid,m_valid,l_done,f_done,m_done,l_error,f_error,m_error;
 wire [9:0] l_index[0:1],f_index[0:1],m_index[0:1];wire [31:0] l_data[0:1],f_data[0:1],m_data[0:1];
 wire [1:0] attention_ready=saved_full ? f_ready : l_ready;
 wire [1:0] attention_vector_ready=saved_full ? f_vector_ready : l_vector_ready;
 wire [1:0] engine_valid=mlp_stage ? m_valid : saved_full ? f_valid : l_valid;
 wire [1:0] engine_done=mlp_stage ? m_done : saved_full ? f_done : l_done;
 wire [1:0] engine_error=mlp_stage ? m_error : saved_full ? f_error : l_error;
 wire [1:0] completed=finished | engine_done;
 wire [9:0] engine_index[0:1];wire [31:0] engine_data[0:1];
 wire reduce_input_valid=phase==REDUCE_SEND && (&engine_valid);
 wire engine_pop=phase==ERROR_DRAIN || (reduce_input_valid && reduce_ready);
 wire result_phase=phase==REDUCE_READ || phase==REDUCE_SEND || phase==REDUCE_WAIT;
 wire reduce_output_ready=phase==ERROR_DRAIN || (result_phase && (!mlp_stage || out_ready));
 wire attention_start=phase==ATTN_START;
 wire mlp_start=phase==MLP_START;
 wire broadcast_ready=post_norm ? (&m_vector_ready) : (&attention_vector_ready);
 wire broadcast_valid=phase==NORM_DRAIN && n_valid && broadcast_ready;
 assign start_ready=phase==IDLE && n_ready && reduce_ready && (&m_ready) && (layer_full ? (&f_ready) : (&l_ready)) && !reset_reduce && !reset;
 assign vector_ready=phase==IDLE && !start && !reset;
 assign norm_ready=vector_ready;
 assign param_ready=phase==IDLE && !start && !reset && (layer_full ? f_param_ready[param_core] : l_param_ready[param_core]);
 assign out_valid=result_phase && mlp_stage && reduce_valid && !error;
 assign out_data=reduce_data;assign out_index=reduce_index;
 QwenVectorNormFp32 norm(.clk(clk),.reset(reset),.start(phase==NORM_START),.start_ready(n_ready),
  .length_minus_one(10'd1023),.variance_scale(32'h3a800000),.epsilon(32'h358637bd),.post_scale(32'h3f800000),
  .input_valid(phase==NORM_SEND),.input_ready(n_input_ready),.input_data(hidden_read),.input_gamma(norm_gamma),
  .out_valid(n_valid),.out_ready(phase==NORM_DRAIN && broadcast_ready),.out_index(n_index),.out_data(n_data),.done(n_done));
 QwenResidualReduceFp32 reducer(.clk(clk),.reset(reset || reset_reduce),.in_valid(reduce_input_valid),.in_ready(reduce_ready),
  .core0_data(engine_data[0]),.core1_data(engine_data[1]),.residual_data(hidden_read),.in_index(join_index),
  .out_valid(reduce_valid),.out_ready(reduce_output_ready),.out_data(reduce_data),.out_index(reduce_index));
 wire [1:0] l_arvalid;
 wire [1:0] l_arready;
 wire [79:0] l_araddr;
 wire [15:0] l_arlen;
 wire [5:0] l_arsize;
 wire [3:0] l_arburst;
 wire [1:0] l_rvalid;
 wire [1:0] l_rready;
 wire [255:0] l_rdata;
 wire [1:0] l_rlast;
 wire [3:0] l_rresp;
 wire [1:0] l_awvalid;
 wire [1:0] l_awready;
 wire [79:0] l_awaddr;
 wire [15:0] l_awlen;
 wire [5:0] l_awsize;
 wire [3:0] l_awburst;
 wire [1:0] l_wvalid;
 wire [1:0] l_wready;
 wire [255:0] l_wdata;
 wire [31:0] l_wstrb;
 wire [1:0] l_wlast;
 wire [1:0] l_bvalid;
 wire [1:0] l_bready;
 wire [3:0] l_bresp;
 wire [1:0] f_arvalid;
 wire [1:0] f_arready;
 wire [79:0] f_araddr;
 wire [15:0] f_arlen;
 wire [5:0] f_arsize;
 wire [3:0] f_arburst;
 wire [1:0] f_rvalid;
 wire [1:0] f_rready;
 wire [255:0] f_rdata;
 wire [1:0] f_rlast;
 wire [3:0] f_rresp;
 wire [1:0] f_awvalid;
 wire [1:0] f_awready;
 wire [79:0] f_awaddr;
 wire [15:0] f_awlen;
 wire [5:0] f_awsize;
 wire [3:0] f_awburst;
 wire [1:0] f_wvalid;
 wire [1:0] f_wready;
 wire [255:0] f_wdata;
 wire [31:0] f_wstrb;
 wire [1:0] f_wlast;
 wire [1:0] f_bvalid;
 wire [1:0] f_bready;
 wire [3:0] f_bresp;
 wire [1:0] m_arvalid;
 wire [1:0] m_arready;
 wire [79:0] m_araddr;
 wire [15:0] m_arlen;
 wire [5:0] m_arsize;
 wire [3:0] m_arburst;
 wire [1:0] m_rvalid;
 wire [1:0] m_rready;
 wire [255:0] m_rdata;
 wire [1:0] m_rlast;
 wire [3:0] m_rresp;
 wire [1:0] m_awvalid;
 wire [1:0] m_awready;
 wire [79:0] m_awaddr;
 wire [15:0] m_awlen;
 wire [5:0] m_awsize;
 wire [3:0] m_awburst;
 wire [1:0] m_wvalid;
 wire [1:0] m_wready;
 wire [255:0] m_wdata;
 wire [31:0] m_wstrb;
 wire [1:0] m_wlast;
 wire [1:0] m_bvalid;
 wire [1:0] m_bready;
 wire [3:0] m_bresp;
 genvar c;
 generate for(c=0;c<2;c=c+1)begin:cores
  wire active_l=engine_running && !mlp_stage && !saved_full;
  wire active_f=engine_running && !mlp_stage && saved_full;
  wire active_m=engine_running && mlp_stage;
  assign engine_index[c]=mlp_stage ? m_index[c] : saved_full ? f_index[c] : l_index[c];
  assign engine_data[c]=mlp_stage ? m_data[c] : saved_full ? f_data[c] : l_data[c];
  assign arvalid[c*1+:1]=active_l ? l_arvalid[c*1+:1] : active_f ? f_arvalid[c*1+:1] : active_m ? m_arvalid[c*1+:1] : '0;
  assign l_arready[c*1+:1]=active_l && arready[c*1+:1];
  assign f_arready[c*1+:1]=active_f && arready[c*1+:1];
  assign m_arready[c*1+:1]=active_m && arready[c*1+:1];
  assign araddr[c*40+:40]=active_l ? l_araddr[c*40+:40] : active_f ? f_araddr[c*40+:40] : active_m ? m_araddr[c*40+:40] : '0;
  assign arlen[c*8+:8]=active_l ? l_arlen[c*8+:8] : active_f ? f_arlen[c*8+:8] : active_m ? m_arlen[c*8+:8] : '0;
  assign arsize[c*3+:3]=active_l ? l_arsize[c*3+:3] : active_f ? f_arsize[c*3+:3] : active_m ? m_arsize[c*3+:3] : '0;
  assign arburst[c*2+:2]=active_l ? l_arburst[c*2+:2] : active_f ? f_arburst[c*2+:2] : active_m ? m_arburst[c*2+:2] : '0;
  assign l_rvalid[c*1+:1]=active_l && rvalid[c*1+:1];
  assign f_rvalid[c*1+:1]=active_f && rvalid[c*1+:1];
  assign m_rvalid[c*1+:1]=active_m && rvalid[c*1+:1];
  assign rready[c*1+:1]=active_l ? l_rready[c*1+:1] : active_f ? f_rready[c*1+:1] : active_m ? m_rready[c*1+:1] : '0;
  assign l_rdata[c*128+:128]=rdata[c*128+:128];
  assign f_rdata[c*128+:128]=rdata[c*128+:128];
  assign m_rdata[c*128+:128]=rdata[c*128+:128];
  assign l_rlast[c*1+:1]=rlast[c*1+:1];
  assign f_rlast[c*1+:1]=rlast[c*1+:1];
  assign m_rlast[c*1+:1]=rlast[c*1+:1];
  assign l_rresp[c*2+:2]=rresp[c*2+:2];
  assign f_rresp[c*2+:2]=rresp[c*2+:2];
  assign m_rresp[c*2+:2]=rresp[c*2+:2];
  assign awvalid[c*1+:1]=active_l ? l_awvalid[c*1+:1] : active_f ? f_awvalid[c*1+:1] : active_m ? m_awvalid[c*1+:1] : '0;
  assign l_awready[c*1+:1]=active_l && awready[c*1+:1];
  assign f_awready[c*1+:1]=active_f && awready[c*1+:1];
  assign m_awready[c*1+:1]=active_m && awready[c*1+:1];
  assign awaddr[c*40+:40]=active_l ? l_awaddr[c*40+:40] : active_f ? f_awaddr[c*40+:40] : active_m ? m_awaddr[c*40+:40] : '0;
  assign awlen[c*8+:8]=active_l ? l_awlen[c*8+:8] : active_f ? f_awlen[c*8+:8] : active_m ? m_awlen[c*8+:8] : '0;
  assign awsize[c*3+:3]=active_l ? l_awsize[c*3+:3] : active_f ? f_awsize[c*3+:3] : active_m ? m_awsize[c*3+:3] : '0;
  assign awburst[c*2+:2]=active_l ? l_awburst[c*2+:2] : active_f ? f_awburst[c*2+:2] : active_m ? m_awburst[c*2+:2] : '0;
  assign wvalid[c*1+:1]=active_l ? l_wvalid[c*1+:1] : active_f ? f_wvalid[c*1+:1] : active_m ? m_wvalid[c*1+:1] : '0;
  assign l_wready[c*1+:1]=active_l && wready[c*1+:1];
  assign f_wready[c*1+:1]=active_f && wready[c*1+:1];
  assign m_wready[c*1+:1]=active_m && wready[c*1+:1];
  assign wdata[c*128+:128]=active_l ? l_wdata[c*128+:128] : active_f ? f_wdata[c*128+:128] : active_m ? m_wdata[c*128+:128] : '0;
  assign wstrb[c*16+:16]=active_l ? l_wstrb[c*16+:16] : active_f ? f_wstrb[c*16+:16] : active_m ? m_wstrb[c*16+:16] : '0;
  assign wlast[c*1+:1]=active_l ? l_wlast[c*1+:1] : active_f ? f_wlast[c*1+:1] : active_m ? m_wlast[c*1+:1] : '0;
  assign l_bvalid[c*1+:1]=active_l && bvalid[c*1+:1];
  assign f_bvalid[c*1+:1]=active_f && bvalid[c*1+:1];
  assign m_bvalid[c*1+:1]=active_m && bvalid[c*1+:1];
  assign bready[c*1+:1]=active_l ? l_bready[c*1+:1] : active_f ? f_bready[c*1+:1] : active_m ? m_bready[c*1+:1] : '0;
  assign l_bresp[c*2+:2]=bresp[c*2+:2];
  assign f_bresp[c*2+:2]=bresp[c*2+:2];
  assign m_bresp[c*2+:2]=bresp[c*2+:2];
  assign m_awvalid[c*1+:1]='0;
  assign m_awaddr[c*40+:40]='0;
  assign m_awlen[c*8+:8]='0;
  assign m_awsize[c*3+:3]='0;
  assign m_awburst[c*2+:2]='0;
  assign m_wvalid[c*1+:1]='0;
  assign m_wdata[c*128+:128]='0;
  assign m_wstrb[c*16+:16]='0;
  assign m_wlast[c*1+:1]='0;
  assign m_bready[c*1+:1]='0;
  QwenProjectedLinear8 #(.INT4(INT4)) linear_engine(.x_arvalid(l_x_arvalid[c*1+:1]),.x_arready(l_x_arready[c*1+:1]),.x_araddr(l_x_araddr[c*40+:40]),.x_arlen(l_x_arlen[c*8+:8]),.x_arsize(l_x_arsize[c*3+:3]),.x_arburst(l_x_arburst[c*2+:2]),.x_rvalid(l_x_rvalid[c*1+:1]),.x_rready(l_x_rready[c*1+:1]),.x_rdata(l_x_rdata[c*128+:128]),.x_rlast(l_x_rlast[c*1+:1]),.x_rresp(l_x_rresp[c*2+:2]),.clk(clk),.reset(reset),.start(attention_start && !saved_full),.start_ready(l_ready[c]),.clear_state(saved_clear),
   .qkv_base(bases[0][c*40+:40]),.z_base(bases[1][c*40+:40]),.a_base(bases[2][c*40+:40]),.b_base(bases[3][c*40+:40]),.out_base(bases[4][c*40+:40]),.recurrent_base(bases[5][c*40+:40]),.convolution_base(bases[6][c*40+:40]),
   .param_valid(param_valid && phase==IDLE && !start && !layer_full && param_core==1'(c)),.param_ready(l_param_ready[c]),.param_kind(param_kind),.param_index(param_index),.param_data(param_data),
   .vector_valid(broadcast_valid && !post_norm && !saved_full),.vector_ready(l_vector_ready[c]),.vector_index(n_index),.vector_data(n_data),
   .out_valid(l_valid[c]),.out_ready(active_l && engine_pop),.out_index(l_index[c]),.out_data(l_data[c]),.done(l_done[c]),.error(l_error[c]),.error_detail(linear_detail[c]),
   .arvalid(l_arvalid[c*1+:1]),
   .arready(l_arready[c*1+:1]),
   .araddr(l_araddr[c*40+:40]),
   .arlen(l_arlen[c*8+:8]),
   .arsize(l_arsize[c*3+:3]),
   .arburst(l_arburst[c*2+:2]),
   .rvalid(l_rvalid[c*1+:1]),
   .rready(l_rready[c*1+:1]),
   .rdata(l_rdata[c*128+:128]),
   .rlast(l_rlast[c*1+:1]),
   .rresp(l_rresp[c*2+:2]),
   .awvalid(l_awvalid[c*1+:1]),
   .awready(l_awready[c*1+:1]),
   .awaddr(l_awaddr[c*40+:40]),
   .awlen(l_awlen[c*8+:8]),
   .awsize(l_awsize[c*3+:3]),
   .awburst(l_awburst[c*2+:2]),
   .wvalid(l_wvalid[c*1+:1]),
   .wready(l_wready[c*1+:1]),
   .wdata(l_wdata[c*128+:128]),
   .wstrb(l_wstrb[c*16+:16]),
   .wlast(l_wlast[c*1+:1]),
   .bvalid(l_bvalid[c*1+:1]),
   .bready(l_bready[c*1+:1]),
   .bresp(l_bresp[c*2+:2]));
  QwenProjectedFull4 #(.INT4(INT4)) full_engine(.x_arvalid(f_x_arvalid[c*1+:1]),.x_arready(f_x_arready[c*1+:1]),.x_araddr(f_x_araddr[c*40+:40]),.x_arlen(f_x_arlen[c*8+:8]),.x_arsize(f_x_arsize[c*3+:3]),.x_arburst(f_x_arburst[c*2+:2]),.x_rvalid(f_x_rvalid[c*1+:1]),.x_rready(f_x_rready[c*1+:1]),.x_rdata(f_x_rdata[c*128+:128]),.x_rlast(f_x_rlast[c*1+:1]),.x_rresp(f_x_rresp[c*2+:2]),.clk(clk),.reset(reset),.start(attention_start && saved_full),.start_ready(f_ready[c]),.token_index(position),
   .q_base(bases[0][c*40+:40]),.gate_base(bases[1][c*40+:40]),.k_base(bases[2][c*40+:40]),.v_base(bases[3][c*40+:40]),.out_base(bases[4][c*40+:40]),.key_base(bases[5][c*40+:40]),.value_base(bases[6][c*40+:40]),
   .param_valid(param_valid && phase==IDLE && !start && layer_full && param_core==1'(c)),.param_ready(f_param_ready[c]),.param_kind(param_kind),.param_index(param_index),.param_data(param_data),
   .vector_valid(broadcast_valid && !post_norm && saved_full),.vector_ready(f_vector_ready[c]),.vector_index(n_index),.vector_data(n_data),
   .out_valid(f_valid[c]),.out_ready(active_f && engine_pop),.out_index(f_index[c]),.out_data(f_data[c]),.done(f_done[c]),.error(f_error[c]),
   .arvalid(f_arvalid[c*1+:1]),
   .arready(f_arready[c*1+:1]),
   .araddr(f_araddr[c*40+:40]),
   .arlen(f_arlen[c*8+:8]),
   .arsize(f_arsize[c*3+:3]),
   .arburst(f_arburst[c*2+:2]),
   .rvalid(f_rvalid[c*1+:1]),
   .rready(f_rready[c*1+:1]),
   .rdata(f_rdata[c*128+:128]),
   .rlast(f_rlast[c*1+:1]),
   .rresp(f_rresp[c*2+:2]),
   .awvalid(f_awvalid[c*1+:1]),
   .awready(f_awready[c*1+:1]),
   .awaddr(f_awaddr[c*40+:40]),
   .awlen(f_awlen[c*8+:8]),
   .awsize(f_awsize[c*3+:3]),
   .awburst(f_awburst[c*2+:2]),
   .wvalid(f_wvalid[c*1+:1]),
   .wready(f_wready[c*1+:1]),
   .wdata(f_wdata[c*128+:128]),
   .wstrb(f_wstrb[c*16+:16]),
   .wlast(f_wlast[c*1+:1]),
   .bvalid(f_bvalid[c*1+:1]),
   .bready(f_bready[c*1+:1]),
   .bresp(f_bresp[c*2+:2]));
  QwenMlpShardFp32 #(.INT4(INT4)) mlp_engine(.x_arvalid(m_x_arvalid[c*1+:1]),.x_arready(m_x_arready[c*1+:1]),.x_araddr(m_x_araddr[c*40+:40]),.x_arlen(m_x_arlen[c*8+:8]),.x_arsize(m_x_arsize[c*3+:3]),.x_arburst(m_x_arburst[c*2+:2]),.x_rvalid(m_x_rvalid[c*1+:1]),.x_rready(m_x_rready[c*1+:1]),.x_rdata(m_x_rdata[c*128+:128]),.x_rlast(m_x_rlast[c*1+:1]),.x_rresp(m_x_rresp[c*2+:2]),.clk(clk),.reset(reset),.start(mlp_start),.start_ready(m_ready[c]),
   .gate_base(bases[7][c*40+:40]),.up_base(bases[8][c*40+:40]),.down_base(bases[9][c*40+:40]),
   .vector_valid(broadcast_valid && post_norm),.vector_ready(m_vector_ready[c]),.vector_index(n_index),.vector_data(n_data),
   .out_valid(m_valid[c]),.out_ready(active_m && engine_pop),.out_index(m_index[c]),.out_data(m_data[c]),.done(m_done[c]),.error(m_error[c]),
   .arvalid(m_arvalid[c*1+:1]),
   .arready(m_arready[c*1+:1]),
   .araddr(m_araddr[c*40+:40]),
   .arlen(m_arlen[c*8+:8]),
   .arsize(m_arsize[c*3+:3]),
   .arburst(m_arburst[c*2+:2]),
   .rvalid(m_rvalid[c*1+:1]),
   .rready(m_rready[c*1+:1]),
   .rdata(m_rdata[c*128+:128]),
   .rlast(m_rlast[c*1+:1]),
   .rresp(m_rresp[c*2+:2]));
 end endgenerate
 always_ff @(posedge clk)begin
  // Mutually exclusive accesses expressed as one write and one sync read port.
  if(hidden_write)hidden[hidden_write_index]<=hidden_write_data;
  if(norm_valid && norm_ready)begin if(norm_post)post_gamma[norm_index]<=norm_data;else pre_gamma[norm_index]<=norm_data;end
  if(phase==NORM_READ || (phase==REDUCE_READ && (&engine_valid)))
   hidden_read<=hidden[phase==NORM_READ ? feed_index : join_index];
  if(phase==NORM_READ)norm_gamma<=post_norm ? post_gamma[feed_index] : pre_gamma[feed_index];
  if(reset)begin phase<=IDLE;saved_full<=0;saved_clear<=0;post_norm<=0;mlp_stage<=0;engine_running<=0;reset_reduce<=0;position<=0;feed_index<=0;join_index<=0;result_count<=0;finished<=0;done<=0;error<=0;end
  else begin
   done<=0;reset_reduce<=0;
   if(engine_running)finished<=completed;
   if(result_phase && reduce_valid && reduce_output_ready)result_count<=result_count+1'b1;
   if(engine_running && (|(engine_done & engine_error)))begin error<=1;phase<=ERROR_DRAIN;end
   else case(phase)
    IDLE:if(start && start_ready)begin
     saved_full<=layer_full;saved_clear<=clear_state;position<=token_index;post_norm<=0;mlp_stage<=0;error<=0;phase<=NORM_START;
     bases[0]<=projection0_base;
     bases[1]<=projection1_base;
     bases[2]<=projection2_base;
     bases[3]<=projection3_base;
     bases[4]<=projection_out_base;
     bases[5]<=state0_base;
     bases[6]<=state1_base;
     bases[7]<=mlp_gate_base;
     bases[8]<=mlp_up_base;
     bases[9]<=mlp_down_base;
    end
    NORM_START:if(n_ready)begin feed_index<=0;phase<=NORM_READ;end
    NORM_READ:phase<=NORM_SEND;
    NORM_SEND:if(n_input_ready)begin if(feed_index==1023)phase<=NORM_DRAIN;else begin feed_index<=feed_index+1'b1;phase<=NORM_READ;end end
    NORM_DRAIN:if(n_done)phase<=post_norm ? MLP_ARM : ATTN_ARM;
    ATTN_ARM:if(&attention_ready)phase<=ATTN_START;
    MLP_ARM:if(&m_ready)phase<=MLP_START;
    ATTN_START:if(attention_start)begin engine_running<=1;finished<=0;join_index<=0;result_count<=0;phase<=REDUCE_READ;end
    MLP_START:if(mlp_start)begin engine_running<=1;mlp_stage<=1;finished<=0;join_index<=0;result_count<=0;phase<=REDUCE_READ;end
    REDUCE_READ:if(&engine_valid)begin
     if(engine_index[0]!=join_index || engine_index[1]!=join_index)begin error<=1;phase<=ERROR_DRAIN;end else phase<=REDUCE_SEND;
    end
    REDUCE_SEND:if(reduce_input_valid && reduce_ready)begin if(join_index==1023)phase<=REDUCE_WAIT;else begin join_index<=join_index+1'b1;phase<=REDUCE_READ;end end
    REDUCE_WAIT:if(result_count==1024 && (&completed))begin
     engine_running<=0;if(mlp_stage)begin done<=1;phase<=IDLE;end else begin post_norm<=1;phase<=NORM_START;end
    end
    ERROR_DRAIN:if(&completed)begin engine_running<=0;reset_reduce<=1;done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end

assign x_arvalid=mlp_stage ? m_x_arvalid : saved_full ? f_x_arvalid : l_x_arvalid;
assign m_x_arready=mlp_stage ? x_arready : 0;
assign f_x_arready=!mlp_stage && saved_full ? x_arready : 0;
assign l_x_arready=!mlp_stage && !saved_full ? x_arready : 0;
assign x_araddr=mlp_stage ? m_x_araddr : saved_full ? f_x_araddr : l_x_araddr;
assign x_arlen=mlp_stage ? m_x_arlen : saved_full ? f_x_arlen : l_x_arlen;
assign x_arsize=mlp_stage ? m_x_arsize : saved_full ? f_x_arsize : l_x_arsize;
assign x_arburst=mlp_stage ? m_x_arburst : saved_full ? f_x_arburst : l_x_arburst;
assign m_x_rvalid=mlp_stage ? x_rvalid : 0;
assign f_x_rvalid=!mlp_stage && saved_full ? x_rvalid : 0;
assign l_x_rvalid=!mlp_stage && !saved_full ? x_rvalid : 0;
assign x_rready=mlp_stage ? m_x_rready : saved_full ? f_x_rready : l_x_rready;
assign m_x_rdata=mlp_stage ? x_rdata : 0;
assign f_x_rdata=!mlp_stage && saved_full ? x_rdata : 0;
assign l_x_rdata=!mlp_stage && !saved_full ? x_rdata : 0;
assign m_x_rlast=mlp_stage ? x_rlast : 0;
assign f_x_rlast=!mlp_stage && saved_full ? x_rlast : 0;
assign l_x_rlast=!mlp_stage && !saved_full ? x_rlast : 0;
assign m_x_rresp=mlp_stage ? x_rresp : 0;
assign f_x_rresp=!mlp_stage && saved_full ? x_rresp : 0;
assign l_x_rresp=!mlp_stage && !saved_full ? x_rresp : 0;
 always_ff @(posedge clk) begin
  if(reset) error_detail<=0;
  else begin
   error_detail[31:0]<=linear_detail[0];error_detail[63:32]<=linear_detail[1];
   error_detail[95:88]<=8'hd1;
   error_detail[65:64]<=error_detail[65:64]|(l_done & l_error);
   error_detail[67:66]<=error_detail[67:66]|(f_done & f_error);
   error_detail[69:68]<=error_detail[69:68]|(m_done & m_error);
   if(phase==REDUCE_READ && (&engine_valid) && (engine_index[0]!=join_index || engine_index[1]!=join_index)) error_detail[70]<=1;
  end
 end
endmodule
