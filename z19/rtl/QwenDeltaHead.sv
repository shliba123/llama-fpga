`timescale 1ns/1ps
// Correctness-first single-head FP32 delta recurrence controller.
// External FP32 ALU: op 0 multiply, 1 add, 2 subtract; separate rounding,
// one outstanding request. State and vectors must be loaded before start.
// Decay is exp(g); q is already L2-normalized and scaled, k normalized.
// This module is not yet integrated into the Z19 datapath.
module QwenDeltaHead #(parameter D=128, parameter AW=$clog2(D*D)) (
 input logic clk, reset,
 input logic load_valid, output logic load_ready,
 input logic [1:0] load_kind, input logic [AW-1:0] load_index,
 input logic [31:0] load_data,
 input logic [AW-1:0] state_read_index, output logic [31:0] state_read_data,
 input logic start, output logic start_ready,
 input logic clear_state, input logic [31:0] decay, beta,
 output logic alu_valid, input logic alu_ready,
 output logic [1:0] alu_op, output logic [31:0] alu_a, alu_b,
 input logic result_valid, output logic result_ready, input logic [31:0] result_data,
 output logic out_valid, input logic out_ready,
 output logic [$clog2(D)-1:0] out_index, output logic [31:0] out_data,
 output logic done
);
 localparam IDLE=0, CLEAR=1, DECAY_REQ=2, DECAY_WAIT=3,
 PROJ_REQ=4, PROJ_WAIT=5, SUM_REQ=6, SUM_WAIT=7,
 SUB_REQ=8, SUB_WAIT=9, BETA_REQ=10, BETA_WAIT=11,
 UPDATE_MUL_REQ=12, UPDATE_MUL_WAIT=13, UPDATE_ADD_REQ=14, UPDATE_ADD_WAIT=15,
 OUT_MUL_REQ=16, OUT_MUL_WAIT=17, OUT_SUM_REQ=18, OUT_SUM_WAIT=19, OUTPUT=20, READ_PREP=21;
 logic [4:0] phase;
 logic [31:0] q [0:D-1], k [0:D-1], v [0:D-1];
 logic [$clog2(D)-1:0] row, col;
 logic [AW-1:0] clear_index;
 logic [31:0] decay_reg, beta_reg, acc, product, delta_reg, updated;
 wire [AW-1:0] address = AW'(row)*AW'(D) + AW'(col);
 (* ram_style="block" *) logic [31:0] memory [0:D*D-1];
 logic [31:0] ram_data;
 wire state_load = load_valid && load_ready && load_kind==0;
 wire state_result = (phase==DECAY_WAIT || phase==UPDATE_ADD_WAIT) && result_valid;
 wire memory_write = !reset && (state_load || phase==CLEAR || state_result);
 wire [AW-1:0] write_address = state_load ? load_index : phase==CLEAR ? clear_index : address;
 wire [31:0] write_data = state_load ? load_data : phase==CLEAR ? 32'd0 : result_data;
 wire [AW-1:0] read_address = phase==IDLE ? state_read_index : address;
 always_ff @(posedge clk) begin
   if(memory_write) memory[write_address]<=write_data;
   ram_data<=memory[read_address];
 end
 assign state_read_data = ram_data;
 assign load_ready = phase==IDLE && !start;
 assign start_ready = phase==IDLE;
 assign out_valid = phase==OUTPUT;
 assign out_index = col;
 assign out_data = acc;
 always_comb begin
   alu_valid=0; alu_op=0; alu_a=0; alu_b=0; result_ready=0;
   case(phase)
    DECAY_REQ: begin alu_valid=1; alu_a=ram_data; alu_b=decay_reg; end
    PROJ_REQ: begin alu_valid=1; alu_a=updated; alu_b=k[row]; end
    SUM_REQ: begin alu_valid=1; alu_op=1; alu_a=acc; alu_b=product; end
    SUB_REQ: begin alu_valid=1; alu_op=2; alu_a=v[col]; alu_b=acc; end
    BETA_REQ: begin alu_valid=1; alu_a=product; alu_b=beta_reg; end
    UPDATE_MUL_REQ: begin alu_valid=1; alu_a=k[row]; alu_b=delta_reg; end
    UPDATE_ADD_REQ: begin alu_valid=1; alu_op=1; alu_a=ram_data; alu_b=product; end
    OUT_MUL_REQ: begin alu_valid=1; alu_a=updated; alu_b=q[row]; end
    OUT_SUM_REQ: begin alu_valid=1; alu_op=1; alu_a=acc; alu_b=product; end
    DECAY_WAIT,PROJ_WAIT,SUM_WAIT,SUB_WAIT,BETA_WAIT,UPDATE_MUL_WAIT,
    UPDATE_ADD_WAIT,OUT_MUL_WAIT,OUT_SUM_WAIT: result_ready=1;
    default: begin end
   endcase
 end
 always_ff @(posedge clk) begin
   if(reset) begin
     phase<=IDLE; row<=0; col<=0; clear_index<=0; done<=0;
     decay_reg<=0; beta_reg<=0; acc<=0; product<=0; delta_reg<=0; updated<=0;
   end else begin
     done<=0;
     if(load_valid && load_ready) begin
       case(load_kind)
        0: begin end
        1: q[load_index[$clog2(D)-1:0]]<=load_data;
        2: k[load_index[$clog2(D)-1:0]]<=load_data;
        3: v[load_index[$clog2(D)-1:0]]<=load_data;
       endcase
     end
     case(phase)
      IDLE: if(start) begin
        row<=0; col<=0; acc<=0; decay_reg<=decay; beta_reg<=beta;
        clear_index<=0; phase<=clear_state ? CLEAR : READ_PREP;
      end
      CLEAR: begin
        if(clear_index==AW'(D*D-1)) phase<=READ_PREP;
        else clear_index<=clear_index+1'b1;
      end
      READ_PREP: phase<=DECAY_REQ;
      DECAY_REQ,PROJ_REQ,SUM_REQ,SUB_REQ,BETA_REQ,UPDATE_MUL_REQ,
      UPDATE_ADD_REQ,OUT_MUL_REQ,OUT_SUM_REQ: if(alu_valid && alu_ready) phase<=phase+1'b1;
      DECAY_WAIT: if(result_valid) begin updated<=result_data; phase<=PROJ_REQ; end
      PROJ_WAIT: if(result_valid) begin product<=result_data; phase<=SUM_REQ; end
      SUM_WAIT: if(result_valid) begin
        acc<=result_data;
        if(row==$clog2(D)'(D-1)) phase<=SUB_REQ;
        else begin row<=row+1'b1; phase<=READ_PREP; end
      end
      SUB_WAIT: if(result_valid) begin product<=result_data; phase<=BETA_REQ; end
      BETA_WAIT: if(result_valid) begin delta_reg<=result_data; row<=0; acc<=0; phase<=UPDATE_MUL_REQ; end
      UPDATE_MUL_WAIT: if(result_valid) begin product<=result_data; phase<=UPDATE_ADD_REQ; end
      UPDATE_ADD_WAIT: if(result_valid) begin updated<=result_data; phase<=OUT_MUL_REQ; end
      OUT_MUL_WAIT: if(result_valid) begin product<=result_data; phase<=OUT_SUM_REQ; end
      OUT_SUM_WAIT: if(result_valid) begin
        acc<=result_data;
        if(row==$clog2(D)'(D-1)) phase<=OUTPUT;
        else begin row<=row+1'b1; phase<=UPDATE_MUL_REQ; end
      end
      OUTPUT: if(out_ready) begin
        if(col==$clog2(D)'(D-1)) begin phase<=IDLE; done<=1; end
        else begin col<=col+1'b1; row<=0; acc<=0; phase<=READ_PREP; end
      end
      default: begin end
     endcase
   end
 end
endmodule
