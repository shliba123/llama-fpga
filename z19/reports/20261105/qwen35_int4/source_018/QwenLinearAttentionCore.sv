`timescale 1ns/1ps
// Projected-input single-layer linear attention core, 16 heads x 128.
// Input kind: 0 QKV[6144],1 Z[2048],2 A[16],3 B[16],4 norm_gamma[128],
// 5 dt_bias[16],6 negative_exp_A[16],7 conv_weights[6144*4].
// Output is gated-normalized [2048], BEFORE out_proj. DDR holds recurrent state.
// Convolution history belongs to this layer and currently stays in local BRAM.
module QwenLinearAttentionCore #(parameter HEADS=16,parameter DELTA_LANES=1,parameter HB=$clog2(HEADS),parameter VB=HB+7,parameter CHANNELS=HEADS*384,parameter CB=$clog2(CHANNELS),parameter WB=$clog2(CHANNELS*4)) (
 input logic clk,reset,
 input logic param_valid,output logic param_ready,input logic [2:0] param_kind,
 input logic [14:0] param_index,input logic [31:0] param_data,
 input logic context_write_valid,output logic context_write_ready,
 input logic [12:0] context_write_index,input logic [127:0] context_write_data,
 input logic [12:0] context_read_index,output logic [127:0] context_read_data,
 input logic start,output logic start_ready,input logic clear_state,input logic [39:0] base_address,
 output logic out_valid,input logic out_ready,output logic [VB-1:0] out_index,output logic [31:0] out_data,
 output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,input logic rlast,input logic [1:0] rresp,
 output logic awvalid,input logic awready,output logic [39:0] awaddr,
 output logic [7:0] awlen,output logic [2:0] awsize,output logic [1:0] awburst,
 output logic wvalid,input logic wready,output logic [127:0] wdata,output logic [15:0] wstrb,output logic wlast,
 input logic bvalid,output logic bready,input logic [1:0] bresp
);
 localparam IDLE=0,CV_START=1,CV_RUN=2,G_START=3,G_WAIT=4,QN_START=5,QN_RUN=6,
 KN_START=7,KN_RUN=8,V_LOAD=9,D_START=10,D_RUN=11,Z_RUN=12,ON_START=13,ON_RUN=14,OUT_DRAIN=15;
 logic [3:0] phase;logic [HB-1:0] head;
 logic saved_clear;logic [39:0] saved_base;
 logic [31:0] raw_qkv[0:CHANNELS-1],activated_qkv[0:CHANNELS-1],z_input[0:HEADS*128-1];
 logic [31:0] a_input[0:HEADS-1],b_input[0:HEADS-1],dt[0:HEADS-1],negative_A[0:HEADS-1],gamma[0:127];
 logic [31:0] core_values[0:127],z_silu[0:127];
 logic [12:0] feed_index,cv_output_count;logic [7:0] z_output_count;
 logic feed_valid;logic [31:0] feed_data,feed_gamma;
 logic [31:0] saved_decay,saved_beta;
 logic [6:0] credits,count;logic [5:0] wr,rd;
 logic [31:0] fifo_data[0:63];logic [VB-1:0] fifo_index[0:63],tags[0:7];
 wire cv_context_ready;
 wire cv_ready,cv_weight_ready,cv_input_ready,cv_valid,cv_done;wire [CB-1:0] cv_index;wire [31:0] cv_data;
 wire act_ready,act_valid;wire [31:0] act_data;
 wire gate_ready,gate_valid;wire [31:0] gate_decay,gate_beta;
 wire norm_ready,norm_input_ready,norm_valid,norm_done;wire [9:0] norm_index;wire [31:0] norm_data;
 wire tile_ready,tile_vector_ready,tile_valid,tile_done,tile_error;wire [6:0] tile_index;wire [31:0] tile_data;
 wire norm_running=phase==QN_RUN || phase==KN_RUN || phase==ON_RUN;
 wire norm_start_phase=phase==QN_START || phase==KN_START || phase==ON_START;
 wire feed_accept=feed_valid && ((phase==CV_RUN && cv_input_ready) ||
   (norm_running && norm_input_ready) || (phase==V_LOAD && tile_vector_ready) || (phase==Z_RUN && act_ready));
 wire norm_out_ready=(phase==QN_RUN || phase==KN_RUN) ? tile_vector_ready : phase==ON_RUN && credits<64;
 wire tile_vector_valid=(phase==QN_RUN || phase==KN_RUN) ? norm_valid : phase==V_LOAD && feed_valid;
 wire [1:0] tile_vector_kind=phase==QN_RUN ? 2'd1 : phase==KN_RUN ? 2'd2 : 2'd3;
 wire [6:0] tile_vector_index=phase==V_LOAD ? feed_index[6:0] : norm_index[6:0];
 wire [31:0] tile_vector_data=phase==V_LOAD ? feed_data : norm_data;
 assign param_ready=phase==IDLE && !start && !context_write_valid && (param_kind!=7 || cv_weight_ready);
 assign start_ready=phase==IDLE && cv_ready && !context_write_valid;
 assign context_write_ready=phase==IDLE && !param_valid && cv_context_ready;
 QwenCausalConvPipeline #(.C(CHANNELS)) conv(.clk(clk),.reset(reset),
  .context_write_valid(context_write_valid && phase==IDLE && !param_valid),.context_write_ready(cv_context_ready),
  .context_write_index(context_write_index[CB-1:0]),.context_write_data(context_write_data),
  .context_read_index(context_read_index[CB-1:0]),.context_read_data(context_read_data),
  .weight_valid(param_valid && param_ready && param_kind==7),.weight_ready(cv_weight_ready),
  .weight_index(param_index[WB-1:0]),.weight_data(param_data),.start(phase==CV_START && cv_ready),.start_ready(cv_ready),.clear_state(saved_clear),
  .input_valid(phase==CV_RUN && feed_valid),.input_ready(cv_input_ready),.input_data(feed_data),
  .out_valid(cv_valid),.out_ready(act_ready && phase==CV_RUN),.out_index(cv_index),.out_data(cv_data),.done(cv_done));
 QwenActivationFp32 activation(.clk(clk),.reset(reset),
  .input_valid(phase==CV_RUN ? cv_valid : phase==Z_RUN && feed_valid),.input_ready(act_ready),.sigmoid(1'b0),
  .input_data(phase==CV_RUN ? cv_data : feed_data),.out_valid(act_valid),.out_ready(phase==CV_RUN || phase==Z_RUN),.out_data(act_data));
 QwenDecayGateFp32 gate(.clk(clk),.reset(reset),.start(phase==G_START && gate_ready),.start_ready(gate_ready),
  .a(a_input[head]),.b(b_input[head]),.dt_bias(dt[head]),.negative_exp_A(negative_A[head]),
  .out_valid(gate_valid),.out_ready(phase==G_WAIT),.decay(gate_decay),.beta(gate_beta));
 QwenVectorNormFp32 norm(.clk(clk),.reset(reset),.start(norm_start_phase && norm_ready),.start_ready(norm_ready),
  .length_minus_one(10'd127),.variance_scale(phase==ON_START ? 32'h3c000000 : 32'h3f800000),
  .epsilon(32'h358637bd),.post_scale(phase==QN_START ? 32'h3db504f3 : 32'h3f800000),
  .input_valid(norm_running && feed_valid),.input_ready(norm_input_ready),.input_data(feed_data),.input_gamma(feed_gamma),
  .out_valid(norm_valid),.out_ready(norm_out_ready),.out_index(norm_index),.out_data(norm_data),.done(norm_done));
 QwenDeltaTile #(.PIPELINED(DELTA_LANES==4 ? 2 : 1)) tile(.clk(clk),.reset(reset),
  .vector_valid(tile_vector_valid),.vector_ready(tile_vector_ready),.vector_kind(tile_vector_kind),.vector_index(tile_vector_index),.vector_data(tile_vector_data),
  .start(phase==D_START && tile_ready),.start_ready(tile_ready),.clear_state(saved_clear),.base_address(saved_base+(40'(head)<<16)),
  .decay(saved_decay),.beta(saved_beta),.out_valid(tile_valid),.out_ready(phase==D_RUN),.out_index(tile_index),.out_data(tile_data),.done(tile_done),.error(tile_error),
  .arvalid(arvalid),.arready(arready),.araddr(araddr),.arlen(arlen),.arsize(arsize),.arburst(arburst),
  .rvalid(rvalid),.rready(rready),.rdata(rdata),.rlast(rlast),.rresp(rresp),
  .awvalid(awvalid),.awready(awready),.awaddr(awaddr),.awlen(awlen),.awsize(awsize),.awburst(awburst),
  .wvalid(wvalid),.wready(wready),.wdata(wdata),.wstrb(wstrb),.wlast(wlast),.bvalid(bvalid),.bready(bready),.bresp(bresp));
 wire gated_accept=norm_valid && norm_out_ready && phase==ON_RUN;
 wire gated_valid;wire [31:0] gated_data;
 wire pop=out_valid && out_ready;
 wire gated_push=gated_valid && (phase==ON_RUN || phase==OUT_DRAIN) && !reset;
 assign out_valid=count!=0 && !reset;assign out_index=fifo_index[rd];assign out_data=fifo_data[rd];
 fp32mul8 output_gate(.aclk(clk),.s_axis_a_tvalid(gated_accept),.s_axis_a_tdata(norm_data),
  .s_axis_b_tvalid(gated_accept),.s_axis_b_tdata(z_silu[norm_index[6:0]]),.m_axis_result_tvalid(gated_valid),.m_axis_result_tdata(gated_data));
 integer j;
 always_ff @(posedge clk)begin
  if(param_valid && param_ready)case(param_kind)
   0:raw_qkv[param_index[CB-1:0]]<=param_data;
   1:z_input[param_index[VB-1:0]]<=param_data;
   2:a_input[param_index[HB-1:0]]<=param_data;
   3:b_input[param_index[HB-1:0]]<=param_data;
   4:gamma[param_index[6:0]]<=param_data;
   5:dt[param_index[HB-1:0]]<=param_data;
   6:negative_A[param_index[HB-1:0]]<=param_data;
   default:begin end
  endcase
  tags[0]<={head,norm_index[6:0]};for(j=1;j<8;j=j+1)tags[j]<=tags[j-1];
  if(reset)begin phase<=IDLE;head<=0;saved_clear<=0;saved_base<=0;feed_index<=0;cv_output_count<=0;z_output_count<=0;
   feed_valid<=0;feed_data<=0;feed_gamma<=0;saved_decay<=0;saved_beta<=0;credits<=0;count<=0;wr<=0;rd<=0;done<=0;error<=0;
  end else begin
   done<=0;
   case({gated_accept,pop})2'b10:credits<=credits+1'b1;2'b01:credits<=credits-1'b1;default:begin end endcase
   case({gated_push,pop})2'b10:count<=count+1'b1;2'b01:count<=count-1'b1;default:begin end endcase
   if(gated_push)begin fifo_data[wr]<=gated_data;fifo_index[wr]<=tags[7];wr<=wr+1'b1;end
   if(pop)begin
    rd<=rd+1'b1;
    if(out_index[6:0]==127)begin
     if(head==HB'(HEADS-1))begin phase<=IDLE;done<=1;end else begin head<=head+1'b1;phase<=G_START;end
    end
   end
   if(feed_accept)begin feed_valid<=0;feed_index<=feed_index+1'b1;end
   if(!feed_valid && ((phase==CV_RUN && feed_index<13'(CHANNELS)) || ((norm_running || phase==V_LOAD || phase==Z_RUN) && feed_index<128)))begin
    feed_valid<=1;feed_gamma<=phase==ON_RUN ? gamma[feed_index[6:0]] : 32'h3f800000;
    case(phase)
     CV_RUN:feed_data<=raw_qkv[feed_index[CB-1:0]];
     QN_RUN:feed_data<=activated_qkv[CB'({head,feed_index[6:0]})];
     KN_RUN:feed_data<=activated_qkv[CB'(HEADS*128)+CB'({head,feed_index[6:0]})];
     V_LOAD:feed_data<=activated_qkv[CB'(HEADS*256)+CB'({head,feed_index[6:0]})];
     Z_RUN:feed_data<=z_input[{head,feed_index[6:0]}];
     ON_RUN:feed_data<=core_values[feed_index[6:0]];
     default:begin end
    endcase
   end
   if(phase==CV_RUN && act_valid)begin
    activated_qkv[cv_output_count[CB-1:0]]<=act_data;
    if(cv_output_count==13'(CHANNELS-1))begin phase<=G_START;head<=0;feed_valid<=0;end
    else cv_output_count<=cv_output_count+1'b1;
   end
   if(phase==D_RUN && tile_valid)core_values[tile_index]<=tile_data;
   if(phase==Z_RUN && act_valid)begin
    z_silu[z_output_count[6:0]]<=act_data;
    if(z_output_count==127)begin phase<=ON_START;feed_valid<=0;end else z_output_count<=z_output_count+1'b1;
   end
   case(phase)
    IDLE:if(start && start_ready)begin saved_base<=base_address;saved_clear<=clear_state;phase<=CV_START;feed_index<=0;feed_valid<=0;cv_output_count<=0;error<=0;end
    CV_START:if(cv_ready)phase<=CV_RUN;
    G_START:if(gate_ready)phase<=G_WAIT;
    G_WAIT:if(gate_valid)begin saved_decay<=gate_decay;saved_beta<=gate_beta;phase<=QN_START;end
    QN_START:if(norm_ready)begin feed_index<=0;feed_valid<=0;phase<=QN_RUN;end
    QN_RUN:if(norm_done)phase<=KN_START;
    KN_START:if(norm_ready)begin feed_index<=0;feed_valid<=0;phase<=KN_RUN;end
    KN_RUN:if(norm_done)begin feed_index<=0;feed_valid<=0;phase<=V_LOAD;end
    V_LOAD:if(feed_accept && feed_index==127)begin feed_valid<=0;phase<=D_START;end
    D_START:if(tile_ready)phase<=D_RUN;
    D_RUN:if(tile_done)begin
     if(tile_error)begin error<=1;phase<=IDLE;done<=1;end
     else begin phase<=Z_RUN;feed_index<=0;feed_valid<=0;z_output_count<=0;end
    end
    ON_START:if(norm_ready)begin feed_index<=0;feed_valid<=0;phase<=ON_RUN;end
    ON_RUN:if(norm_done)phase<=OUT_DRAIN;
    default:begin end
   endcase
  end
 end
endmodule
