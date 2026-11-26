`timescale 1ns/1ps
// 128 FP32 values -> signed A16 with one shared power-of-two scale.
// RNE, symmetric saturation +/-32767, scale exponent clamped at -149.
// Nonfinite blocks produce done+error without publishing any values.
module QwenBlockQuant16(
 input logic clk,reset,input logic in_valid,output logic in_ready,input logic [31:0] in_data,
 output logic out_valid,input logic out_ready,output logic signed [15:0] out_data,
 output logic [6:0] out_index,output logic signed [8:0] scale_exponent,
 output logic done,error
);
 typedef enum logic [2:0] {LOAD,SCALE,READ,PREP,SHIFT,ROUND,OUTPUT} phase_t;
 phase_t phase;
 (* ram_style="block" *)logic [31:0] memory[0:127];
 logic [23:0] mantissa_reg;logic signed [9:0] shift_reg;logic sign_reg;
 logic [15:0] quotient_reg;logic round_up;
 logic [31:0] shifted_quotient,remainder,halfway;
 wire [15:0] rounded=quotient_reg+{15'd0,round_up};
 logic [31:0] read_data;logic [30:0] maximum;logic [6:0] position;logic bad;
 function automatic signed [8:0] choose_scale(input logic [30:0] value);
  integer exponent,i,highest;
  begin
   highest=0;for(i=0;i<23;i=i+1)if(value[i])highest=i;
   if(value==0)exponent=0;
   else if(value[30:23]!=0)exponent=int'(value[30:23])-141;
   else exponent=highest-163;
   if(exponent < -149)exponent=-149;
   choose_scale=9'(exponent);
  end
 endfunction
 always_comb begin
  shifted_quotient=0;remainder=0;halfway=0;
  if(shift_reg<=0)shifted_quotient={8'd0,mantissa_reg};
  else if(shift_reg<=24)begin
   shifted_quotient={8'd0,mantissa_reg}>>shift_reg;
   remainder={8'd0,mantissa_reg}&((32'd1<<shift_reg)-1'b1);
   halfway=32'd1<<(shift_reg-1'b1);
  end
 end
 assign in_ready=phase==LOAD && !reset;
 assign out_valid=phase==OUTPUT && !reset;
 assign out_index=position;
 always_ff @(posedge clk)begin
  if(in_valid && in_ready)memory[position]<=in_data;
  read_data<=memory[position];
  if(reset)begin phase<=LOAD;maximum<=0;position<=0;bad<=0;done<=0;error<=0;scale_exponent<=0;out_data<=0;end
  else begin
   done<=0;
   case(phase)
    LOAD:if(in_valid && in_ready)begin
     if(position==0)begin maximum<=in_data[30:0];bad<=in_data[30:23]==255;error<=0;end
     else begin if(in_data[30:0]>maximum)maximum<=in_data[30:0];bad<=bad || in_data[30:23]==255;end
     if(position==127)begin
      position<=0;
      if(bad || in_data[30:23]==255)begin error<=1;done<=1;end
      else phase<=SCALE;
     end else position<=position+1'b1;
    end
    SCALE:begin scale_exponent<=choose_scale(maximum);phase<=READ;end
    READ:phase<=PREP;
    PREP:begin
     mantissa_reg<={(read_data[30:23]!=0),read_data[22:0]};sign_reg<=read_data[31];
     shift_reg<=read_data[30:23]!=0 ? 10'(int'(scale_exponent)+150-int'(read_data[30:23])) : 10'(int'(scale_exponent)+149);
     phase<=SHIFT;
    end
    SHIFT:begin
     quotient_reg<=shifted_quotient>32767 ? 16'd32767 : shifted_quotient[15:0];
     round_up<=shift_reg>0 && shift_reg<=24 && shifted_quotient<32767 && (remainder>halfway || (remainder==halfway && shifted_quotient[0]));
     phase<=ROUND;
    end
    ROUND:begin out_data<=sign_reg ? -$signed(rounded) : $signed(rounded);phase<=OUTPUT;end
    OUTPUT:if(out_ready)begin
     if(position==127)begin done<=1;phase<=LOAD;position<=0;end
     else begin position<=position+1'b1;phase<=READ;end
    end
    default:phase<=LOAD;
   endcase
  end
 end
endmodule
