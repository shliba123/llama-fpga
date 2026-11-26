`timescale 1ns/1ps
// One state element/cycle pipelined recurrence. 128 interleaved column sums
// separate updates of each accumulator by 128 cycles (> FP32 add latency).
// IP latencies must remain mul=8 and add=11. State readback is synchronous.
module QwenDeltaHeadPipeline (
 input logic clk,reset,
 input logic load_valid,output logic load_ready,input logic [1:0] load_kind,
 input logic [13:0] load_index,input logic [31:0] load_data,
 input logic [13:0] state_read_index,output logic [31:0] state_read_data,
 input logic block_load_valid,output logic block_load_ready,
 input logic [11:0] block_load_index,input logic [127:0] block_load_data,
 output logic [127:0] state_read_block,
 input logic start,output logic start_ready,input logic clear_state,
 input logic [31:0] decay,beta,
 output logic out_valid,input logic out_ready,output logic [6:0] out_index,
 output logic [31:0] out_data,output logic done
);
 localparam IDLE=0,CLEAR=1,P1=2,P1_DRAIN=3,DELTA=4,DELTA_DRAIN=5,P2=6,P2_DRAIN=7,OUTPUT=8;
 logic [3:0] phase;
 logic [6:0] reset_drain,out_pos;
 logic [13:0] issue;
 logic [31:0] decay_reg,beta_reg;
 (* ram_style="block" *) logic [127:0] memory[0:4095];
 logic [31:0] q[0:127],k[0:127],v[0:127],projection[0:127],delta[0:127],outputs[0:127];
 logic [127:0] read_block;
 logic [1:0] read_lane;
 wire [31:0] read_data=read_block[read_lane*32+:32];
 logic seed1,seed2;
 logic [13:0] seed_index;
 wire [13:0] read_index=phase==IDLE ? state_read_index : issue;
 assign state_read_data=read_data;assign state_read_block=read_block;
 assign block_load_ready=phase==IDLE && !start;
 assign load_ready=phase==IDLE && !start;
 assign start_ready=phase==IDLE && reset_drain==0;
 assign out_valid=phase==OUTPUT;assign out_index=out_pos;assign out_data=outputs[out_pos];
 wire p1_active=phase==P1 || phase==P1_DRAIN;
 wire p2_active=phase==P2 || phase==P2_DRAIN;
 wire d_active=phase==DELTA || phase==DELTA_DRAIN;
 wire m1_valid,m2_valid,a1_valid,sub_valid,beta_valid,m3_valid,a2_valid,m4_valid,a3_valid;
 wire [31:0] m1_data,m2_data,a1_data,sub_data,beta_data,m3_data,a2_data,m4_data,a3_data;
 logic [13:0] t_m1[0:7],t_m2[0:7],t_a1[0:10],t_m3[0:7],t_a2[0:10],t_m4[0:7],t_a3[0:10];
 logic [6:0] t_sub[0:10],t_beta[0:7];
 logic [31:0] state_delay[0:7];
 wire [31:0] p1_acc=t_m2[7][13:7]==0 ? 32'd0 : projection[t_m2[7][6:0]];
 wire [31:0] p2_acc=t_m4[7][13:7]==0 ? 32'd0 : outputs[t_m4[7][6:0]];
 wire [31:0] negative_projection=projection[issue[6:0]] ^ 32'h80000000;
 fp32mul8 p1_decay(.aclk(clk),.s_axis_a_tvalid(seed1),.s_axis_a_tdata(read_data),
  .s_axis_b_tvalid(seed1),.s_axis_b_tdata(decay_reg),.m_axis_result_tvalid(m1_valid),.m_axis_result_tdata(m1_data));
 fp32mul8 p1_product(.aclk(clk),.s_axis_a_tvalid(m1_valid && p1_active),.s_axis_a_tdata(m1_data),
  .s_axis_b_tvalid(m1_valid && p1_active),.s_axis_b_tdata(k[t_m1[7][13:7]]),.m_axis_result_tvalid(m2_valid),.m_axis_result_tdata(m2_data));
 fp32add11 p1_sum(.aclk(clk),.s_axis_a_tvalid(m2_valid && p1_active),.s_axis_a_tdata(m2_data),
  .s_axis_b_tvalid(m2_valid && p1_active),.s_axis_b_tdata(p1_acc),.m_axis_result_tvalid(a1_valid),.m_axis_result_tdata(a1_data));
 fp32add11 delta_sub(.aclk(clk),.s_axis_a_tvalid(phase==DELTA),.s_axis_a_tdata(v[issue[6:0]]),
  .s_axis_b_tvalid(phase==DELTA),.s_axis_b_tdata(negative_projection),.m_axis_result_tvalid(sub_valid),.m_axis_result_tdata(sub_data));
 fp32mul8 delta_beta(.aclk(clk),.s_axis_a_tvalid(sub_valid && d_active),.s_axis_a_tdata(sub_data),
  .s_axis_b_tvalid(sub_valid && d_active),.s_axis_b_tdata(beta_reg),.m_axis_result_tvalid(beta_valid),.m_axis_result_tdata(beta_data));
 fp32mul8 p2_product(.aclk(clk),.s_axis_a_tvalid(seed2),.s_axis_a_tdata(k[seed_index[13:7]]),
  .s_axis_b_tvalid(seed2),.s_axis_b_tdata(delta[seed_index[6:0]]),.m_axis_result_tvalid(m3_valid),.m_axis_result_tdata(m3_data));
 fp32add11 p2_update(.aclk(clk),.s_axis_a_tvalid(m3_valid && p2_active),.s_axis_a_tdata(m3_data),
  .s_axis_b_tvalid(m3_valid && p2_active),.s_axis_b_tdata(state_delay[7]),.m_axis_result_tvalid(a2_valid),.m_axis_result_tdata(a2_data));
 fp32mul8 p2_output(.aclk(clk),.s_axis_a_tvalid(a2_valid && p2_active),.s_axis_a_tdata(a2_data),
  .s_axis_b_tvalid(a2_valid && p2_active),.s_axis_b_tdata(q[t_a2[10][13:7]]),.m_axis_result_tvalid(m4_valid),.m_axis_result_tdata(m4_data));
 fp32add11 p2_sum(.aclk(clk),.s_axis_a_tvalid(m4_valid && p2_active),.s_axis_a_tdata(m4_data),
  .s_axis_b_tvalid(m4_valid && p2_active),.s_axis_b_tdata(p2_acc),.m_axis_result_tvalid(a3_valid),.m_axis_result_tdata(a3_data));
 wire external_write=load_valid && load_ready && load_kind==0;
 wire block_write=block_load_valid && block_load_ready;
 wire scalar_write=external_write || (p1_active && m1_valid) || (p2_active && a2_valid);
 wire [13:0] scalar_address=external_write ? load_index : p1_active ? t_m1[7] : t_a2[10];
 wire [31:0] scalar_data=external_write ? load_data : p1_active ? m1_data : a2_data;
 wire [3:0] mem_we=reset ? 4'd0 : block_write || phase==CLEAR ? 4'hf : scalar_write ? (4'b0001<<scalar_address[1:0]) : 4'd0;
 wire [11:0] mem_wa=block_write ? block_load_index : phase==CLEAR ? issue[11:0] : scalar_address[13:2];
 wire [127:0] mem_wd=block_write ? block_load_data : phase==CLEAR ? 128'd0 : {4{scalar_data}};
 integer bank;
 always_ff @(posedge clk) begin
  for(bank=0;bank<4;bank=bank+1)if(mem_we[bank])memory[mem_wa][bank*32+:32]<=mem_wd[bank*32+:32];
  read_block<=memory[read_index[13:2]];read_lane<=read_index[1:0];
 end
 integer j;
 always_ff @(posedge clk) begin
  // Data/tag pipelines need no reset: result valid and phase gate consumption.
  t_m1[0]<=seed_index;t_m2[0]<=t_m1[7];t_a1[0]<=t_m2[7];
  t_sub[0]<=issue[6:0];t_beta[0]<=t_sub[10];
  t_m3[0]<=seed_index;state_delay[0]<=read_data;t_a2[0]<=t_m3[7];t_m4[0]<=t_a2[10];t_a3[0]<=t_m4[7];
  for(j=1;j<8;j=j+1)begin
   t_m1[j]<=t_m1[j-1];t_m2[j]<=t_m2[j-1];t_beta[j]<=t_beta[j-1];t_m3[j]<=t_m3[j-1];t_m4[j]<=t_m4[j-1];state_delay[j]<=state_delay[j-1];
  end
  for(j=1;j<11;j=j+1)begin t_a1[j]<=t_a1[j-1];t_sub[j]<=t_sub[j-1];t_a2[j]<=t_a2[j-1];t_a3[j]<=t_a3[j-1];end
  if(reset)begin phase<=IDLE;reset_drain<=64;seed1<=0;seed2<=0;seed_index<=0;issue<=0;out_pos<=0;done<=0;decay_reg<=0;beta_reg<=0;end
  else begin
   done<=0;if(reset_drain!=0)reset_drain<=reset_drain-1'b1;
   seed1<=phase==P1;seed2<=phase==P2;seed_index<=issue;
   if(load_valid && load_ready)case(load_kind)
    1:q[load_index[6:0]]<=load_data;
    2:k[load_index[6:0]]<=load_data;
    3:v[load_index[6:0]]<=load_data;
    default:begin end
   endcase
   if(p1_active && a1_valid)projection[t_a1[10][6:0]]<=a1_data;
   if(d_active && beta_valid)delta[t_beta[7]]<=beta_data;
   if(p2_active && a3_valid)outputs[t_a3[10][6:0]]<=a3_data;
   case(phase)
    IDLE:if(start && start_ready)begin issue<=0;decay_reg<=decay;beta_reg<=beta;phase<=clear_state ? CLEAR : P1;end
    CLEAR:if(issue==4095)begin issue<=0;phase<=P1;end else issue<=issue+1'b1;
    P1:if(issue==16383)phase<=P1_DRAIN;else issue<=issue+1'b1;
    P1_DRAIN:if(a1_valid && t_a1[10]==16383)begin issue<=0;phase<=DELTA;end
    DELTA:if(issue==127)phase<=DELTA_DRAIN;else issue<=issue+1'b1;
    DELTA_DRAIN:if(beta_valid && t_beta[7]==127)begin issue<=0;phase<=P2;end
    P2:if(issue==16383)phase<=P2_DRAIN;else issue<=issue+1'b1;
    P2_DRAIN:if(a3_valid && t_a3[10]==16383)begin out_pos<=0;phase<=OUTPUT;end
    OUTPUT:if(out_ready)begin if(out_pos==127)begin done<=1;phase<=IDLE;end else out_pos<=out_pos+1'b1;end
    default:begin end
   endcase
  end
 end
endmodule
