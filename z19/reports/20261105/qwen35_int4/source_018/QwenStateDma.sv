`timescale 1ns/1ps
// One 128x128 FP32 head (64 KiB), 128-bit AXI, 16-beat aligned bursts.
// No transaction IDs: connect to an exclusive/in-order master interface.
// All addresses must be 256-byte aligned. Local read data has one clock latency.
module QwenStateDma (
 input logic clk, reset,
 input logic start, output logic start_ready, input logic store,
 input logic [39:0] base_address, output logic done, error,
 output logic local_write_valid,input logic local_write_ready,
 output logic [13:0] local_write_index,output logic [31:0] local_write_data,
 output logic [13:0] local_read_index,input logic [31:0] local_read_data,
 output logic arvalid,input logic arready,output logic [39:0] araddr,
 output logic [7:0] arlen,output logic [2:0] arsize,output logic [1:0] arburst,
 input logic rvalid,output logic rready,input logic [127:0] rdata,
 input logic rlast,input logic [1:0] rresp,
 output logic awvalid,input logic awready,output logic [39:0] awaddr,
 output logic [7:0] awlen,output logic [2:0] awsize,output logic [1:0] awburst,
 output logic wvalid,input logic wready,output logic [127:0] wdata,
 output logic [15:0] wstrb,output logic wlast,
 input logic bvalid,output logic bready,input logic [1:0] bresp
);
 localparam IDLE=0,AR=1,READ=2,UNPACK=3,AW=4,PACK=5,WRITE=6,RESP=7,PACK_CAPTURE=8;
 logic [3:0] phase;
 logic [39:0] base;
 logic [7:0] burst;
 logic [3:0] beat;
 logic [1:0] lane;
 logic [127:0] buffer;
 assign start_ready=phase==IDLE;
 assign arvalid=phase==AR;
 assign awvalid=phase==AW;
 assign araddr=base+{24'd0,burst,8'd0}; assign awaddr=araddr;
 assign arlen=15; assign awlen=15;
 assign arsize=4; assign awsize=4;
 assign arburst=1; assign awburst=1;
 assign rready=phase==READ;
 assign wvalid=phase==WRITE; assign wdata=buffer; assign wstrb=16'hffff;
 assign wlast=beat==15;
 assign bready=phase==RESP;
 assign local_write_valid=phase==UNPACK;
 assign local_write_index={burst,beat,lane};
 assign local_read_index={burst,beat,lane};
 assign local_write_data=buffer[lane*32+:32];
 always_ff @(posedge clk) begin
  if(reset) begin phase<=IDLE; burst<=0; beat<=0; lane<=0; base<=0; buffer<=0;done<=0;error<=0;end
  else begin
   done<=0;
   case(phase)
    IDLE: if(start) begin
      base<=base_address;burst<=0;beat<=0;lane<=0;error<=0;
      if(base_address[7:0]!=0 || base_address>40'hffffff0000) begin error<=1;done<=1;end
      else phase<=store ? AW : AR;
    end
    AR: if(arready) phase<=READ;
    READ: if(rvalid) begin
      buffer<=rdata;lane<=0;phase<=UNPACK;
      if(rresp!=0 || rlast!=(beat==15)) error<=1;
    end
    UNPACK: if(local_write_ready) begin
      if(lane==3) begin
        if(beat==15) begin
          beat<=0;
          if(burst==255) begin phase<=IDLE;done<=1;end
          else begin burst<=burst+1'b1;phase<=AR;end
        end else begin beat<=beat+1'b1;phase<=READ;end
      end else lane<=lane+1'b1;
    end
    AW: if(awready) begin lane<=0;phase<=PACK;end
    PACK: phase<=PACK_CAPTURE;
    PACK_CAPTURE: begin
      buffer[lane*32+:32]<=local_read_data;
      if(lane==3) phase<=WRITE;else begin lane<=lane+1'b1;phase<=PACK;end
    end
    WRITE: if(wready) begin
      if(beat==15) phase<=RESP;
      else begin beat<=beat+1'b1;lane<=0;phase<=PACK;end
    end
    RESP: if(bvalid) begin
      if(bresp!=0)error<=1;
      beat<=0;
      if(burst==255) begin phase<=IDLE;done<=1;end
      else begin burst<=burst+1'b1;phase<=AW;end
    end
    default: begin end
   endcase
  end
 end
endmodule
