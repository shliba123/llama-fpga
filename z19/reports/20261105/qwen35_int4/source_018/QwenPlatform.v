`timescale 1ns/1ps
module QwenPlatform #(parameter integer INT4=0,parameter integer HOST_DMA=0)(
(* X_INTERFACE_INFO="xilinx.com:signal:clock:1.0 clk CLK", X_INTERFACE_PARAMETER="ASSOCIATED_BUSIF S_AXI:M0_AXI:M1_AXI:M2_AXI:M3_AXI:M4_AXI:M5_AXI, ASSOCIATED_RESET resetn, FREQ_HZ 199999985" *) input wire clk,
(* X_INTERFACE_INFO="xilinx.com:signal:reset:1.0 resetn RST", X_INTERFACE_PARAMETER="POLARITY ACTIVE_LOW" *) input wire resetn,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *) input wire [0:0] s_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *) output wire [0:0] s_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI AWADDR", X_INTERFACE_PARAMETER="PROTOCOL AXI4LITE, ADDR_WIDTH 13, DATA_WIDTH 32" *) input wire [12:0] s_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI WVALID" *) input wire [0:0] s_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI WREADY" *) output wire [0:0] s_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI WDATA" *) input wire [31:0] s_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *) input wire [3:0] s_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI BVALID" *) output wire [0:0] s_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI BREADY" *) input wire [0:0] s_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI BRESP" *) output wire [1:0] s_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *) input wire [0:0] s_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *) output wire [0:0] s_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *) input wire [12:0] s_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI RVALID" *) output wire [0:0] s_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI RREADY" *) input wire [0:0] s_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI RDATA" *) output wire [31:0] s_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 S_AXI RRESP" *) output wire [1:0] s_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARVALID" *) output wire [0:0] m0_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARREADY" *) input wire [0:0] m0_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARADDR" *) output wire [39:0] m0_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARLEN" *) output wire [7:0] m0_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARSIZE" *) output wire [2:0] m0_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARBURST" *) output wire [1:0] m0_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI RVALID" *) input wire [0:0] m0_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI RREADY" *) output wire [0:0] m0_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI RDATA" *) input wire [127:0] m0_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI RLAST" *) input wire [0:0] m0_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI RRESP" *) input wire [1:0] m0_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWVALID" *) output wire [0:0] m0_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWREADY" *) input wire [0:0] m0_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWADDR" *) output wire [39:0] m0_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWLEN" *) output wire [7:0] m0_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWSIZE" *) output wire [2:0] m0_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWBURST" *) output wire [1:0] m0_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI WVALID" *) output wire [0:0] m0_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI WREADY" *) input wire [0:0] m0_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI WDATA" *) output wire [127:0] m0_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI WSTRB" *) output wire [15:0] m0_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI WLAST" *) output wire [0:0] m0_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI BVALID" *) input wire [0:0] m0_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI BREADY" *) output wire [0:0] m0_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI BRESP" *) input wire [1:0] m0_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARCACHE" *) output wire [3:0] m0_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWCACHE" *) output wire [3:0] m0_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARPROT" *) output wire [2:0] m0_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWPROT" *) output wire [2:0] m0_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI ARLOCK" *) output wire [0:0] m0_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M0_AXI AWLOCK" *) output wire [0:0] m0_awlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARVALID" *) output wire [0:0] m1_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARREADY" *) input wire [0:0] m1_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARADDR" *) output wire [39:0] m1_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARLEN" *) output wire [7:0] m1_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARSIZE" *) output wire [2:0] m1_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARBURST" *) output wire [1:0] m1_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI RVALID" *) input wire [0:0] m1_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI RREADY" *) output wire [0:0] m1_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI RDATA" *) input wire [127:0] m1_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI RLAST" *) input wire [0:0] m1_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI RRESP" *) input wire [1:0] m1_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWVALID" *) output wire [0:0] m1_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWREADY" *) input wire [0:0] m1_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWADDR" *) output wire [39:0] m1_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWLEN" *) output wire [7:0] m1_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWSIZE" *) output wire [2:0] m1_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWBURST" *) output wire [1:0] m1_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI WVALID" *) output wire [0:0] m1_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI WREADY" *) input wire [0:0] m1_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI WDATA" *) output wire [127:0] m1_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI WSTRB" *) output wire [15:0] m1_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI WLAST" *) output wire [0:0] m1_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI BVALID" *) input wire [0:0] m1_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI BREADY" *) output wire [0:0] m1_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI BRESP" *) input wire [1:0] m1_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARCACHE" *) output wire [3:0] m1_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWCACHE" *) output wire [3:0] m1_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARPROT" *) output wire [2:0] m1_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWPROT" *) output wire [2:0] m1_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI ARLOCK" *) output wire [0:0] m1_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M1_AXI AWLOCK" *) output wire [0:0] m1_awlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARVALID" *) output wire [0:0] m2_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARREADY" *) input wire [0:0] m2_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARADDR" *) output wire [39:0] m2_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARLEN" *) output wire [7:0] m2_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARSIZE" *) output wire [2:0] m2_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARBURST" *) output wire [1:0] m2_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI RVALID" *) input wire [0:0] m2_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI RREADY" *) output wire [0:0] m2_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI RDATA" *) input wire [127:0] m2_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI RLAST" *) input wire [0:0] m2_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI RRESP" *) input wire [1:0] m2_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWVALID" *) output wire [0:0] m2_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWREADY" *) input wire [0:0] m2_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWADDR" *) output wire [39:0] m2_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWLEN" *) output wire [7:0] m2_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWSIZE" *) output wire [2:0] m2_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWBURST" *) output wire [1:0] m2_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI WVALID" *) output wire [0:0] m2_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI WREADY" *) input wire [0:0] m2_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI WDATA" *) output wire [127:0] m2_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI WSTRB" *) output wire [15:0] m2_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI WLAST" *) output wire [0:0] m2_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI BVALID" *) input wire [0:0] m2_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI BREADY" *) output wire [0:0] m2_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI BRESP" *) input wire [1:0] m2_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARCACHE" *) output wire [3:0] m2_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWCACHE" *) output wire [3:0] m2_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARPROT" *) output wire [2:0] m2_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWPROT" *) output wire [2:0] m2_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI ARLOCK" *) output wire [0:0] m2_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M2_AXI AWLOCK" *) output wire [0:0] m2_awlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARVALID" *) output wire [0:0] m3_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARREADY" *) input wire [0:0] m3_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARADDR" *) output wire [39:0] m3_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARLEN" *) output wire [7:0] m3_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARSIZE" *) output wire [2:0] m3_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARBURST" *) output wire [1:0] m3_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI RVALID" *) input wire [0:0] m3_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI RREADY" *) output wire [0:0] m3_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI RDATA" *) input wire [127:0] m3_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI RLAST" *) input wire [0:0] m3_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI RRESP" *) input wire [1:0] m3_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWVALID" *) output wire [0:0] m3_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWREADY" *) input wire [0:0] m3_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWADDR" *) output wire [39:0] m3_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWLEN" *) output wire [7:0] m3_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWSIZE" *) output wire [2:0] m3_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWBURST" *) output wire [1:0] m3_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI WVALID" *) output wire [0:0] m3_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI WREADY" *) input wire [0:0] m3_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI WDATA" *) output wire [127:0] m3_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI WSTRB" *) output wire [15:0] m3_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI WLAST" *) output wire [0:0] m3_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI BVALID" *) input wire [0:0] m3_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI BREADY" *) output wire [0:0] m3_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI BRESP" *) input wire [1:0] m3_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARCACHE" *) output wire [3:0] m3_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWCACHE" *) output wire [3:0] m3_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARPROT" *) output wire [2:0] m3_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWPROT" *) output wire [2:0] m3_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI ARLOCK" *) output wire [0:0] m3_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M3_AXI AWLOCK" *) output wire [0:0] m3_awlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARVALID" *) output wire [0:0] m4_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARREADY" *) input wire [0:0] m4_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARADDR" *) output wire [39:0] m4_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARLEN" *) output wire [7:0] m4_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARSIZE" *) output wire [2:0] m4_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARBURST" *) output wire [1:0] m4_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI RVALID" *) input wire [0:0] m4_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI RREADY" *) output wire [0:0] m4_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI RDATA" *) input wire [127:0] m4_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI RLAST" *) input wire [0:0] m4_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI RRESP" *) input wire [1:0] m4_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWVALID" *) output wire [0:0] m4_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWREADY" *) input wire [0:0] m4_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWADDR" *) output wire [39:0] m4_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWLEN" *) output wire [7:0] m4_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWSIZE" *) output wire [2:0] m4_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWBURST" *) output wire [1:0] m4_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI WVALID" *) output wire [0:0] m4_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI WREADY" *) input wire [0:0] m4_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI WDATA" *) output wire [127:0] m4_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI WSTRB" *) output wire [15:0] m4_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI WLAST" *) output wire [0:0] m4_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI BVALID" *) input wire [0:0] m4_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI BREADY" *) output wire [0:0] m4_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI BRESP" *) input wire [1:0] m4_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARCACHE" *) output wire [3:0] m4_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWCACHE" *) output wire [3:0] m4_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARPROT" *) output wire [2:0] m4_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWPROT" *) output wire [2:0] m4_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI ARLOCK" *) output wire [0:0] m4_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M4_AXI AWLOCK" *) output wire [0:0] m4_awlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARVALID" *) output wire [0:0] m5_arvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARREADY" *) input wire [0:0] m5_arready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARADDR" *) output wire [39:0] m5_araddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARLEN" *) output wire [7:0] m5_arlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARSIZE" *) output wire [2:0] m5_arsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARBURST" *) output wire [1:0] m5_arburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI RVALID" *) input wire [0:0] m5_rvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI RREADY" *) output wire [0:0] m5_rready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI RDATA" *) input wire [127:0] m5_rdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI RLAST" *) input wire [0:0] m5_rlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI RRESP" *) input wire [1:0] m5_rresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWVALID" *) output wire [0:0] m5_awvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWREADY" *) input wire [0:0] m5_awready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWADDR" *) output wire [39:0] m5_awaddr,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWLEN" *) output wire [7:0] m5_awlen,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWSIZE" *) output wire [2:0] m5_awsize,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWBURST" *) output wire [1:0] m5_awburst,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI WVALID" *) output wire [0:0] m5_wvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI WREADY" *) input wire [0:0] m5_wready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI WDATA" *) output wire [127:0] m5_wdata,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI WSTRB" *) output wire [15:0] m5_wstrb,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI WLAST" *) output wire [0:0] m5_wlast,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI BVALID" *) input wire [0:0] m5_bvalid,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI BREADY" *) output wire [0:0] m5_bready,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI BRESP" *) input wire [1:0] m5_bresp,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARCACHE" *) output wire [3:0] m5_arcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWCACHE" *) output wire [3:0] m5_awcache,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARPROT" *) output wire [2:0] m5_arprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWPROT" *) output wire [2:0] m5_awprot,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI ARLOCK" *) output wire [0:0] m5_arlock,
(* X_INTERFACE_INFO="xilinx.com:interface:aximm:1.0 M5_AXI AWLOCK" *) output wire [0:0] m5_awlock
);
wire [1:0] c_arvalid;
wire [1:0] c_arready;
// Preserve burst offsets for the two validated low-DDR model windows.
function [39:0] native_ddr_address(input [39:0] logical_address);
    native_ddr_address = {9'b0, logical_address[31], ~logical_address[31],
                          1'b0, logical_address[27:0]};
endfunction
wire [79:0] c_araddr;
wire [15:0] c_arlen;
wire [5:0] c_arsize;
wire [3:0] c_arburst;
wire [1:0] c_rvalid;
wire [1:0] c_rready;
wire [255:0] c_rdata;
wire [1:0] c_rlast;
wire [3:0] c_rresp;
wire [1:0] c_awvalid;
wire [1:0] c_awready;
wire [79:0] c_awaddr;
wire [15:0] c_awlen;
wire [5:0] c_awsize;
wire [3:0] c_awburst;
wire [1:0] c_wvalid;
wire [1:0] c_wready;
wire [255:0] c_wdata;
wire [31:0] c_wstrb;
wire [1:0] c_wlast;
wire [1:0] c_bvalid;
wire [1:0] c_bready;
wire [3:0] c_bresp;
wire [1:0] c_x_arvalid;
wire [1:0] c_x_arready;
wire [79:0] c_x_araddr;
wire [15:0] c_x_arlen;
wire [5:0] c_x_arsize;
wire [3:0] c_x_arburst;
wire [1:0] c_x_rvalid;
wire [1:0] c_x_rready;
wire [255:0] c_x_rdata;
wire [1:0] c_x_rlast;
wire [3:0] c_x_rresp;
wire c_p_arvalid;
wire c_p_arready;
wire [39:0] c_p_araddr;
wire [7:0] c_p_arlen;
wire [2:0] c_p_arsize;
wire [1:0] c_p_arburst;
wire c_p_rvalid;
wire c_p_rready;
wire [127:0] c_p_rdata;
wire c_p_rlast;
wire [1:0] c_p_rresp;
QwenComputeHost #(.INT4(INT4),.HOST_DMA(HOST_DMA)) compute(.p_arvalid(c_p_arvalid),.p_arready(c_p_arready),.p_araddr(c_p_araddr),.p_arlen(c_p_arlen),.p_arsize(c_p_arsize),.p_arburst(c_p_arburst),.p_rvalid(c_p_rvalid),.p_rready(c_p_rready),.p_rdata(c_p_rdata),.p_rlast(c_p_rlast),.p_rresp(c_p_rresp),.x_arvalid(c_x_arvalid),.x_arready(c_x_arready),.x_araddr(c_x_araddr),.x_arlen(c_x_arlen),.x_arsize(c_x_arsize),.x_arburst(c_x_arburst),.x_rvalid(c_x_rvalid),.x_rready(c_x_rready),.x_rdata(c_x_rdata),.x_rlast(c_x_rlast),.x_rresp(c_x_rresp),.clk(clk),.reset(!resetn),.s_awvalid(s_awvalid),.s_awready(s_awready),.s_awaddr(s_awaddr),.s_wvalid(s_wvalid),.s_wready(s_wready),.s_wdata(s_wdata),.s_wstrb(s_wstrb),.s_bvalid(s_bvalid),.s_bready(s_bready),.s_bresp(s_bresp),.s_arvalid(s_arvalid),.s_arready(s_arready),.s_araddr(s_araddr),.s_rvalid(s_rvalid),.s_rready(s_rready),.s_rdata(s_rdata),.s_rresp(s_rresp),.arvalid(c_arvalid),.arready(c_arready),.araddr(c_araddr),.arlen(c_arlen),.arsize(c_arsize),.arburst(c_arburst),.rvalid(c_rvalid),.rready(c_rready),.rdata(c_rdata),.rlast(c_rlast),.rresp(c_rresp),.awvalid(c_awvalid),.awready(c_awready),.awaddr(c_awaddr),.awlen(c_awlen),.awsize(c_awsize),.awburst(c_awburst),.wvalid(c_wvalid),.wready(c_wready),.wdata(c_wdata),.wstrb(c_wstrb),.wlast(c_wlast),.bvalid(c_bvalid),.bready(c_bready),.bresp(c_bresp));
assign m0_awvalid=c_awvalid[0+:1];
assign c_awready[0+:1]=m0_awready;
assign m0_awaddr=(INT4 && HOST_DMA) ? native_ddr_address(c_awaddr[0+:40]) : c_awaddr[0+:40];
assign m0_awlen=c_awlen[0+:8];
assign m0_awsize=c_awsize[0+:3];
assign m0_awburst=c_awburst[0+:2];
assign m0_wvalid=c_wvalid[0+:1];
assign c_wready[0+:1]=m0_wready;
assign m0_wdata=c_wdata[0+:128];
assign m0_wstrb=c_wstrb[0+:16];
assign m0_wlast=c_wlast[0+:1];
assign c_bvalid[0+:1]=m0_bvalid;
assign m0_bready=c_bready[0+:1];
assign c_bresp[0+:2]=m0_bresp;
assign m1_awvalid=0;
assign m1_awaddr=0;
assign m1_awlen=0;
assign m1_awsize=0;
assign m1_awburst=0;
assign m1_wvalid=0;
assign m1_wdata=0;
assign m1_wstrb=0;
assign m1_wlast=0;
assign m1_bready=0;
assign m2_awvalid=0;
assign m2_awaddr=0;
assign m2_awlen=0;
assign m2_awsize=0;
assign m2_awburst=0;
assign m2_wvalid=0;
assign m2_wdata=0;
assign m2_wstrb=0;
assign m2_wlast=0;
assign m2_bready=0;
assign m3_awvalid=0;
assign m3_awaddr=0;
assign m3_awlen=0;
assign m3_awsize=0;
assign m3_awburst=0;
assign m3_wvalid=0;
assign m3_wdata=0;
assign m3_wstrb=0;
assign m3_wlast=0;
assign m3_bready=0;
assign m4_awvalid=c_awvalid[1+:1];
assign c_awready[1+:1]=m4_awready;
assign m4_awaddr=(INT4 && HOST_DMA) ? native_ddr_address(c_awaddr[40+:40]) : c_awaddr[40+:40];
assign m4_awlen=c_awlen[8+:8];
assign m4_awsize=c_awsize[3+:3];
assign m4_awburst=c_awburst[2+:2];
assign m4_wvalid=c_wvalid[1+:1];
assign c_wready[1+:1]=m4_wready;
assign m4_wdata=c_wdata[128+:128];
assign m4_wstrb=c_wstrb[16+:16];
assign m4_wlast=c_wlast[1+:1];
assign c_bvalid[1+:1]=m4_bvalid;
assign m4_bready=c_bready[1+:1];
assign c_bresp[2+:2]=m4_bresp;
assign m5_awvalid=0;
assign m5_awaddr=0;
assign m5_awlen=0;
assign m5_awsize=0;
assign m5_awburst=0;
assign m5_wvalid=0;
assign m5_wdata=0;
assign m5_wstrb=0;
assign m5_wlast=0;
assign m5_bready=0;
assign m0_arcache=4'b0011;assign m0_awcache=4'b0011;assign m0_arprot=0;assign m0_awprot=0;assign m0_arlock=0;assign m0_awlock=0;
assign m1_arcache=4'b0011;assign m1_awcache=4'b0011;assign m1_arprot=0;assign m1_awprot=0;assign m1_arlock=0;assign m1_awlock=0;
assign m2_arcache=4'b0011;assign m2_awcache=4'b0011;assign m2_arprot=0;assign m2_awprot=0;assign m2_arlock=0;assign m2_awlock=0;
assign m3_arcache=4'b0011;assign m3_awcache=4'b0011;assign m3_arprot=0;assign m3_awprot=0;assign m3_arlock=0;assign m3_awlock=0;
assign m4_arcache=4'b0011;assign m4_awcache=4'b0011;assign m4_arprot=0;assign m4_awprot=0;assign m4_arlock=0;assign m4_awlock=0;
assign m5_arcache=4'b0011;assign m5_awcache=4'b0011;assign m5_arprot=0;assign m5_awprot=0;assign m5_arlock=0;assign m5_awlock=0;
generate if(INT4)begin:parallel_int4_reads
assign m0_arvalid=c_arvalid[0+:1];
assign c_arready[0+:1]=m0_arready;
assign m0_araddr=(INT4 && HOST_DMA) ? native_ddr_address(c_araddr[0+:40]) : c_araddr[0+:40];
assign m0_arlen=c_arlen[0+:8];
assign m0_arsize=c_arsize[0+:3];
assign m0_arburst=c_arburst[0+:2];
assign c_rvalid[0+:1]=m0_rvalid;
assign m0_rready=c_rready[0+:1];
assign c_rdata[0+:128]=m0_rdata;
assign c_rlast[0+:1]=m0_rlast;
assign c_rresp[0+:2]=m0_rresp;
assign m1_arvalid=c_x_arvalid[0+:1];
assign c_x_arready[0+:1]=m1_arready;
assign m1_araddr=(INT4 && HOST_DMA) ? native_ddr_address(c_x_araddr[0+:40]) : c_x_araddr[0+:40];
assign m1_arlen=c_x_arlen[0+:8];
assign m1_arsize=c_x_arsize[0+:3];
assign m1_arburst=c_x_arburst[0+:2];
assign c_x_rvalid[0+:1]=m1_rvalid;
assign m1_rready=c_x_rready[0+:1];
assign c_x_rdata[0+:128]=m1_rdata;
assign c_x_rlast[0+:1]=m1_rlast;
assign c_x_rresp[0+:2]=m1_rresp;
assign m4_arvalid=c_arvalid[1+:1];
assign c_arready[1+:1]=m4_arready;
assign m4_araddr=(INT4 && HOST_DMA) ? native_ddr_address(c_araddr[40+:40]) : c_araddr[40+:40];
assign m4_arlen=c_arlen[8+:8];
assign m4_arsize=c_arsize[3+:3];
assign m4_arburst=c_arburst[2+:2];
assign c_rvalid[1+:1]=m4_rvalid;
assign m4_rready=c_rready[1+:1];
assign c_rdata[128+:128]=m4_rdata;
assign c_rlast[1+:1]=m4_rlast;
assign c_rresp[2+:2]=m4_rresp;
assign m5_arvalid=c_x_arvalid[1+:1];
assign c_x_arready[1+:1]=m5_arready;
assign m5_araddr=(INT4 && HOST_DMA) ? native_ddr_address(c_x_araddr[40+:40]) : c_x_araddr[40+:40];
assign m5_arlen=c_x_arlen[8+:8];
assign m5_arsize=c_x_arsize[3+:3];
assign m5_arburst=c_x_arburst[2+:2];
assign c_x_rvalid[1+:1]=m5_rvalid;
assign m5_rready=c_x_rready[1+:1];
assign c_x_rdata[128+:128]=m5_rdata;
assign c_x_rlast[1+:1]=m5_rlast;
assign c_x_rresp[2+:2]=m5_rresp;
assign m2_arvalid=c_p_arvalid;
assign c_p_arready=m2_arready;
assign m2_araddr=(INT4 && HOST_DMA) ? native_ddr_address(c_p_araddr) : c_p_araddr;
assign m2_arlen=c_p_arlen;
assign m2_arsize=c_p_arsize;
assign m2_arburst=c_p_arburst;
assign c_p_rvalid=m2_rvalid;
assign m2_rready=c_p_rready;
assign c_p_rdata=m2_rdata;
assign c_p_rlast=m2_rlast;
assign c_p_rresp=m2_rresp;
assign m3_arvalid=0;
assign m3_araddr=0;
assign m3_arlen=0;
assign m3_arsize=0;
assign m3_arburst=0;
assign m3_rready=0;
end else begin:legacy_striped_reads
QwenReadStripe #(.PORTS(4)) stripe0(.clk(clk),.reset(!resetn),.arvalid(c_arvalid[0+:1]),.arready(c_arready[0+:1]),.araddr(c_araddr[0+:40]),.arlen(c_arlen[0+:8]),.arsize(c_arsize[0+:3]),.arburst(c_arburst[0+:2]),.rvalid(c_rvalid[0+:1]),.rready(c_rready[0+:1]),.rdata(c_rdata[0+:128]),.rlast(c_rlast[0+:1]),.rresp(c_rresp[0+:2]),.m_arvalid({m3_arvalid,m2_arvalid,m1_arvalid,m0_arvalid}),.m_arready({m3_arready,m2_arready,m1_arready,m0_arready}),.m_araddr({m3_araddr,m2_araddr,m1_araddr,m0_araddr}),.m_arlen({m3_arlen,m2_arlen,m1_arlen,m0_arlen}),.m_arsize({m3_arsize,m2_arsize,m1_arsize,m0_arsize}),.m_arburst({m3_arburst,m2_arburst,m1_arburst,m0_arburst}),.m_rvalid({m3_rvalid,m2_rvalid,m1_rvalid,m0_rvalid}),.m_rready({m3_rready,m2_rready,m1_rready,m0_rready}),.m_rdata({m3_rdata,m2_rdata,m1_rdata,m0_rdata}),.m_rlast({m3_rlast,m2_rlast,m1_rlast,m0_rlast}),.m_rresp({m3_rresp,m2_rresp,m1_rresp,m0_rresp}));
QwenReadStripe #(.PORTS(2)) stripe1(.clk(clk),.reset(!resetn),.arvalid(c_arvalid[1+:1]),.arready(c_arready[1+:1]),.araddr(c_araddr[40+:40]),.arlen(c_arlen[8+:8]),.arsize(c_arsize[3+:3]),.arburst(c_arburst[2+:2]),.rvalid(c_rvalid[1+:1]),.rready(c_rready[1+:1]),.rdata(c_rdata[128+:128]),.rlast(c_rlast[1+:1]),.rresp(c_rresp[2+:2]),.m_arvalid({m5_arvalid,m4_arvalid}),.m_arready({m5_arready,m4_arready}),.m_araddr({m5_araddr,m4_araddr}),.m_arlen({m5_arlen,m4_arlen}),.m_arsize({m5_arsize,m4_arsize}),.m_arburst({m5_arburst,m4_arburst}),.m_rvalid({m5_rvalid,m4_rvalid}),.m_rready({m5_rready,m4_rready}),.m_rdata({m5_rdata,m4_rdata}),.m_rlast({m5_rlast,m4_rlast}),.m_rresp({m5_rresp,m4_rresp}));
assign c_p_arready=0;
assign c_p_rvalid=0;
assign c_p_rdata=0;
assign c_p_rlast=0;
assign c_p_rresp=0;
assign c_x_arready=0;
assign c_x_rvalid=0;
assign c_x_rdata=0;
assign c_x_rlast=0;
assign c_x_rresp=0;
end endgenerate
endmodule
