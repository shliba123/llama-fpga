module PlatformTest(
 input logic clk,reset,
 output logic [2:0] stage,
 output logic [5:0] linear_detail,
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

// The primary read bus uses unprefixed signals. The extra read bus uses x_.
`define PROFILE_AXI_READ(PORT, PREFIX, LANE) \
    .PORT``_arvalid(PREFIX``arvalid[LANE]), \
    .PORT``_arready(PREFIX``arready[LANE]), \
    .PORT``_araddr(PREFIX``araddr[LANE * 40 +: 40]), \
    .PORT``_arlen(PREFIX``arlen[LANE * 8 +: 8]), \
    .PORT``_arsize(PREFIX``arsize[LANE * 3 +: 3]), \
    .PORT``_arburst(PREFIX``arburst[LANE * 2 +: 2]), \
    .PORT``_rvalid(PREFIX``rvalid[LANE]), \
    .PORT``_rready(PREFIX``rready[LANE]), \
    .PORT``_rdata(PREFIX``rdata[LANE * 128 +: 128]), \
    .PORT``_rlast(PREFIX``rlast[LANE]), \
    .PORT``_rresp(PREFIX``rresp[LANE * 2 +: 2])

`define PROFILE_AXI_WRITE(PORT, LANE) \
    .PORT``_awvalid(awvalid[LANE]), \
    .PORT``_awready(awready[LANE]), \
    .PORT``_awaddr(awaddr[LANE * 40 +: 40]), \
    .PORT``_awlen(awlen[LANE * 8 +: 8]), \
    .PORT``_awsize(awsize[LANE * 3 +: 3]), \
    .PORT``_awburst(awburst[LANE * 2 +: 2]), \
    .PORT``_wvalid(wvalid[LANE]), \
    .PORT``_wready(wready[LANE]), \
    .PORT``_wdata(wdata[LANE * 128 +: 128]), \
    .PORT``_wstrb(wstrb[LANE * 16 +: 16]), \
    .PORT``_wlast(wlast[LANE]), \
    .PORT``_bvalid(bvalid[LANE]), \
    .PORT``_bready(bready[LANE]), \
    .PORT``_bresp(bresp[LANE * 2 +: 2])

`define PROFILE_AXI_IDLE_WRITE(PORT) \
    .PORT``_awvalid(), .PORT``_awready('0), .PORT``_awaddr(), \
    .PORT``_awlen(), .PORT``_awsize(), .PORT``_awburst(), \
    .PORT``_wvalid(), .PORT``_wready('0), .PORT``_wdata(), .PORT``_wstrb(), .PORT``_wlast(), \
    .PORT``_bvalid('0), .PORT``_bready(), .PORT``_bresp('0)

`define PROFILE_AXI_ATTRIBUTES(PORT) \
    .PORT``_arcache(), .PORT``_arprot(), .PORT``_arlock(), \
    .PORT``_awcache(), .PORT``_awprot(), .PORT``_awlock()

QwenPlatform #(.INT4(1),.HOST_DMA(1)) platform(
.clk(clk),
.resetn(!reset),
.s_awvalid(s_awvalid),
.s_awready(s_awready),
.s_awaddr(s_awaddr),
.s_wvalid(s_wvalid),
.s_wready(s_wready),
.s_wdata(s_wdata),
.s_wstrb(s_wstrb),
.s_bvalid(s_bvalid),
.s_bready(s_bready),
.s_bresp(s_bresp),
.s_arvalid(s_arvalid),
.s_arready(s_arready),
.s_araddr(s_araddr),
.s_rvalid(s_rvalid),
.s_rready(s_rready),
.s_rdata(s_rdata),
.s_rresp(s_rresp),
`PROFILE_AXI_READ(m0, , 0),
`PROFILE_AXI_WRITE(m0, 0),
`PROFILE_AXI_ATTRIBUTES(m0),
`PROFILE_AXI_READ(m1, x_, 0),
`PROFILE_AXI_IDLE_WRITE(m1),
`PROFILE_AXI_ATTRIBUTES(m1),
.m2_arvalid(p_arvalid),
.m2_arready(p_arready),
.m2_araddr(p_araddr),
.m2_arlen(p_arlen),
.m2_arsize(p_arsize),
.m2_arburst(p_arburst),
.m2_rvalid(p_rvalid),
.m2_rready(p_rready),
.m2_rdata(p_rdata),
.m2_rlast(p_rlast),
.m2_rresp(p_rresp),
`PROFILE_AXI_IDLE_WRITE(m2),
`PROFILE_AXI_ATTRIBUTES(m2),
.m3_arvalid(),
.m3_arready('0),
.m3_araddr(),
.m3_arlen(),
.m3_arsize(),
.m3_arburst(),
.m3_rvalid('0),
.m3_rready(),
.m3_rdata('0),
.m3_rlast('0),
.m3_rresp('0),
`PROFILE_AXI_IDLE_WRITE(m3),
`PROFILE_AXI_ATTRIBUTES(m3),
`PROFILE_AXI_READ(m4, , 1),
`PROFILE_AXI_WRITE(m4, 1),
`PROFILE_AXI_ATTRIBUTES(m4),
`PROFILE_AXI_READ(m5, x_, 1),
`PROFILE_AXI_IDLE_WRITE(m5),
`PROFILE_AXI_ATTRIBUTES(m5)
);
`undef PROFILE_AXI_READ
`undef PROFILE_AXI_WRITE
`undef PROFILE_AXI_IDLE_WRITE
`undef PROFILE_AXI_ATTRIBUTES

// Simulation-only visibility into the overlap of the two compute cores.
always_comb begin
    if (platform.compute.dma_mode)
        stage = 0;
    else if (platform.compute.head && platform.compute.busy)
        stage = 4;
    else if (!platform.compute.decoder.engine_running)
        stage = 0;
    else if (platform.compute.decoder.mlp_stage)
        stage = 3;
    else
        stage = platform.compute.decoder.saved_full ? 2 : 1;
end
for (genvar c = 0; c < 2; ++c) begin : profile_core
    wire [2:0] tile_phase = platform.compute.decoder.cores[c].linear_engine.linear_core.core.tile.phase;
    always_comb begin
        if (platform.compute.decoder.cores[c].linear_engine.use_dense)
            linear_detail[c*3+:3] = 1;
        else if (platform.compute.decoder.cores[c].linear_engine.linear_core.use_dma)
            linear_detail[c*3+:3] = 2;
        else case (tile_phase)
            1, 2: linear_detail[c*3+:3] = 3;  // Recurrent state LOAD_START, LOAD_WAIT
            3, 4: linear_detail[c*3+:3] = 4;  // RUN_START, RUN_WAIT
            5, 6: linear_detail[c*3+:3] = 5;  // SAVE_START, SAVE_WAIT
            default: linear_detail[c*3+:3] = 0;
        endcase
    end
end
endmodule
