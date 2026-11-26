`timescale 1ns/1ps
// Single outstanding burst; use with current FP32 DMA. No bandwidth claim.
module QwenReadStripe #(parameter PORTS=2,parameter PW=$clog2(PORTS))(
 input logic clk,reset,
 input logic arvalid,output logic arready,input logic [39:0] araddr,input logic [7:0] arlen,input logic [2:0] arsize,input logic [1:0] arburst,
 output logic rvalid,input logic rready,output logic [127:0] rdata,output logic rlast,output logic [1:0] rresp,
 output logic [PORTS-1:0] m_arvalid,input logic [PORTS-1:0] m_arready,
 output logic [PORTS*40-1:0] m_araddr,output logic [PORTS*8-1:0] m_arlen,output logic [PORTS*3-1:0] m_arsize,output logic [PORTS*2-1:0] m_arburst,
 input logic [PORTS-1:0] m_rvalid,output logic [PORTS-1:0] m_rready,
 input logic [PORTS*128-1:0] m_rdata,input logic [PORTS-1:0] m_rlast,input logic [PORTS*2-1:0] m_rresp
);
 logic active;logic [PW-1:0] port_index;
 assign arready=!active && !reset && m_arready[port_index];
 assign rvalid=active && !reset && m_rvalid[port_index];
 assign rdata=m_rdata[port_index*128+:128];assign rresp=m_rresp[port_index*2+:2];assign rlast=m_rlast[port_index];
 genvar i;generate for(i=0;i<PORTS;i=i+1)begin:ports
  assign m_arvalid[i]=arvalid && !active && !reset && port_index==PW'(i);
  assign m_araddr[i*40+:40]=araddr;assign m_arlen[i*8+:8]=arlen;
  assign m_arsize[i*3+:3]=arsize;assign m_arburst[i*2+:2]=arburst;
  assign m_rready[i]=rready && active && !reset && port_index==PW'(i);
 end endgenerate
 always_ff @(posedge clk)begin
  if(reset)begin active<=0;port_index<=0;end
  else begin
   if(arvalid && arready)active<=1;
   if(rvalid && rready && rlast)begin active<=0;if(port_index==PW'(PORTS-1))port_index<=0;else port_index<=port_index+1'b1;end
  end
 end
endmodule
