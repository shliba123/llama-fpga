`timescale 1ns/1ps
// Exact FP32 two-core MLP shard:1024→1792→1024, output is a partial sum.
// Caller reloads normalized input each command and sums both cores before residual.
module QwenMlpShardFp32 #(parameter INT4=0)(
 input logic clk,reset,start,output logic start_ready,
 input logic [39:0] gate_base,up_base,down_base,
 input logic vector_valid,output logic vector_ready,input logic [9:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [9:0] out_index,output logic [31:0] out_data,
 output logic done,error,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,input logic rlast,input logic [1:0] rresp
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
 typedef enum logic [3:0] {IDLE,GATE_START,GATE_RUN,UP_START,UP_RUN,GATE_DRAIN,LOAD_READ,LOAD_SEND,DOWN_START,DOWN_RUN} phase_t;
 phase_t phase;logic [39:0] gb,ub,db;logic [10:0] load_index,activated_count;
 logic holding,abort_gate;logic [31:0] gate_read,activation_read;
 (* ram_style="block" *)logic [31:0] gate_memory[0:1791],activation_memory[0:1791];
 wire dense_ready,dense_vector_ready,dense_valid,dense_done,dense_error;
 wire [16:0] dense_index;wire [31:0] dense_data;
 wire gate_input_ready,gate_valid;wire [10:0] gate_index;wire [31:0] gate_data;
 wire down=phase==DOWN_START || phase==DOWN_RUN;
 wire dense_start=phase==GATE_START || phase==UP_START || phase==DOWN_START;
 wire dense_out_ready=phase==GATE_RUN || (phase==UP_RUN && holding && gate_input_ready) || (phase==DOWN_RUN && out_ready);
 assign start_ready=phase==IDLE && dense_ready && gate_input_ready && !abort_gate && !reset;
 assign vector_ready=phase==IDLE && dense_vector_ready && !start && !reset;
 assign out_valid=phase==DOWN_RUN && dense_valid;assign out_data=dense_data;assign out_index=dense_index[9:0];
 QwenDenseSelect #(.INT4(INT4)) dense(.x_arvalid(x_arvalid),.x_arready(x_arready),.x_araddr(x_araddr),.x_arlen(x_arlen),.x_arsize(x_arsize),.x_arburst(x_arburst),.x_rvalid(x_rvalid),.x_rready(x_rready),.x_rdata(x_rdata),.x_rlast(x_rlast),.x_rresp(x_rresp),.clk(clk),.reset(reset),.start(dense_start),.start_ready(dense_ready),
  .base_address(down ? db : phase==UP_START || phase==UP_RUN ? ub : gb),
  .columns_minus_one(down ? 10'd447 : 10'd255),.rows_minus_one(down ? 17'd1023 : 17'd1791),
  .vector_valid(phase==LOAD_SEND || vector_valid && phase==IDLE && !start),.vector_ready(dense_vector_ready),
  .vector_index(phase==IDLE ? {2'd0,vector_index} : {1'b0,load_index}),.vector_data(phase==IDLE ? vector_data : activation_read),
  .out_valid(dense_valid),.out_ready(dense_out_ready),.out_data(dense_data),.out_index(dense_index),.done(dense_done),.error(dense_error),
  .arvalid(arvalid),.arready(arready),.araddr(araddr),.arlen(arlen),.arsize(arsize),.arburst(arburst),
  .rvalid(rvalid),.rready(rready),.rdata(rdata),.rlast(rlast),.rresp(rresp));
 QwenSigmoidGateFp32 #(.TAG_W(11),.SILU(1)) activation(.clk(clk),.reset(reset || abort_gate),
  .in_valid(phase==UP_RUN && holding && dense_valid),.in_ready(gate_input_ready),
  .in_data(dense_data),.in_gate(gate_read),.in_index(dense_index[10:0]),
  .out_valid(gate_valid),.out_ready(phase==UP_RUN || phase==GATE_DRAIN),.out_data(gate_data),.out_index(gate_index));
 always_ff @(posedge clk)begin
  if(phase==GATE_RUN && dense_valid)gate_memory[dense_index[10:0]]<=dense_data;
  if(phase==UP_RUN && dense_valid && !holding)gate_read<=gate_memory[dense_index[10:0]];
  if(gate_valid && (phase==UP_RUN || phase==GATE_DRAIN))activation_memory[gate_index]<=gate_data;
  if(phase==LOAD_READ)activation_read<=activation_memory[load_index];
  if(reset)begin phase<=IDLE;gb<=0;ub<=0;db<=0;load_index<=0;activated_count<=0;holding<=0;abort_gate<=0;done<=0;error<=0;end
  else begin
   done<=0;abort_gate<=0;
   if(gate_valid && (phase==UP_RUN || phase==GATE_DRAIN))activated_count<=activated_count+1'b1;
   if(phase==UP_RUN && dense_valid && !holding)holding<=1;
   if(phase==UP_RUN && dense_valid && dense_out_ready)holding<=0;
   case(phase)
    IDLE:if(start && start_ready)begin gb<=gate_base;ub<=up_base;db<=down_base;activated_count<=0;holding<=0;error<=0;phase<=GATE_START;end
    GATE_START:if(dense_ready)phase<=GATE_RUN;
    GATE_RUN:if(dense_done)begin if(dense_error)begin error<=1;done<=1;phase<=IDLE;end else phase<=UP_START;end
    UP_START:if(dense_ready)phase<=UP_RUN;
    UP_RUN:if(dense_done)begin if(dense_error)begin error<=1;done<=1;abort_gate<=1;holding<=0;phase<=IDLE;end else phase<=GATE_DRAIN;end
    GATE_DRAIN:if(activated_count==1792)begin load_index<=0;phase<=LOAD_READ;end
    LOAD_READ:phase<=LOAD_SEND;
    LOAD_SEND:if(dense_vector_ready)begin if(load_index==1791)phase<=DOWN_START;else begin load_index<=load_index+1'b1;phase<=LOAD_READ;end end
    DOWN_START:if(dense_ready)phase<=DOWN_RUN;
    DOWN_RUN:if(dense_done)begin error<=dense_error;done<=1;phase<=IDLE;end
    default:phase<=IDLE;
   endcase
  end
 end
endmodule
