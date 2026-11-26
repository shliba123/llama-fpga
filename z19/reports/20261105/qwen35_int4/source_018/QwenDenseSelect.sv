`timescale 1ns/1ps
// FP32 row-major GEMV with AXI128 weight reads. Columns must be a multiple64.
// Outputs provisional until done&&!error; reset needs coordinated AXI reset.
module QwenDenseSelect #(parameter INT4=0)(
 input logic clk,reset,start,output logic start_ready,input logic [39:0] base_address,
 input logic [9:0] columns_minus_one,input logic [16:0] rows_minus_one,
 input logic vector_valid,output logic vector_ready,input logic [11:0] vector_index,input logic [31:0] vector_data,
 output logic out_valid,input logic out_ready,output logic [31:0] out_data,output logic [16:0] out_index,
 output logic [31:0] error_detail,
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
generate if(INT4)begin:int4_path
 QwenDenseDmaInt4Dual engine(.arvalid({x_arvalid,arvalid}),.arready({x_arready,arready}),.araddr({x_araddr,araddr}),.arlen({x_arlen,arlen}),.arsize({x_arsize,arsize}),.arburst({x_arburst,arburst}),.rvalid({x_rvalid,rvalid}),.rready({x_rready,rready}),.rdata({x_rdata,rdata}),.rlast({x_rlast,rlast}),.rresp({x_rresp,rresp}),.*);
end else begin:fp32_path
 assign error_detail=0;
 QwenDenseDmaFp32 engine(.*);
 assign x_arvalid=0;
 assign x_araddr=0;
 assign x_arlen=0;
 assign x_arsize=0;
 assign x_arburst=0;
 assign x_rready=0;
end endgenerate
endmodule
