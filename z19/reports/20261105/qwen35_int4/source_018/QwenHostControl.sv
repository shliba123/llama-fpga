`timescale 1ns/1ps
// AXI-Lite host ABI v1. Full-width aligned accesses only; no software reset.
module QwenHostControl #(parameter [31:0] IDENTITY=32'h51333501)(
 input logic clk,reset,input logic [127:0] diagnostic,
 input logic awvalid,output logic awready,input logic [12:0] awaddr,
 input logic wvalid,output logic wready,input logic [31:0] wdata,input logic [3:0] wstrb,
 output logic bvalid,input logic bready,output logic [1:0] bresp,
 input logic arvalid,output logic arready,input logic [12:0] araddr,
 output logic rvalid,input logic rready,output logic [31:0] rdata,output logic [1:0] rresp,
 output logic [2047:0] configuration,
 output logic start,busy,input logic engine_ready,engine_done,engine_error,
 output logic stream_valid,input logic stream_ready,output logic [1:0] stream_kind,
 output logic [19:0] stream_index,output logic [31:0] stream_data,
 input logic result_valid,input logic [9:0] result_index,input logic [31:0] result_data,
 input logic token_valid,input logic [17:0] token,input logic [31:0] logit
);
 logic have_aw,have_w,waiting_stream,done_flag,error_flag;
 logic [12:0] write_address,read_address;logic [31:0] write_data,index_reg;
 logic [3:0] write_strobe;logic [1:0] read_phase;
 logic [17:0] saved_token;logic [31:0] saved_logit,result_read;
 (* ram_style="block" *) logic [31:0] results[0:1023];
 assign awready=!have_aw && !bvalid && !waiting_stream && !reset;
 assign wready=!have_w && !bvalid && !waiting_stream && !reset;
 assign arready=read_phase==0 && !rvalid && !reset;
 assign stream_valid=waiting_stream && !reset;
 assign stream_index=index_reg[19:0];assign stream_data=write_data;
 integer i;
 always_ff @(posedge clk)begin
  if(result_valid && busy)results[result_index]<=result_data;
  if(read_phase==1 && read_address>=13'h1000)result_read<=results[read_address[11:2]];
  if(reset)begin
   have_aw<=0;have_w<=0;waiting_stream<=0;bvalid<=0;bresp<=0;rvalid<=0;rresp<=0;rdata<=0;
   start<=0;busy<=0;done_flag<=0;error_flag<=0;configuration<=0;index_reg<=0;
   write_address<=0;write_data<=0;write_strobe<=0;read_address<=0;read_phase<=0;
   stream_kind<=0;saved_token<=0;saved_logit<=0;
  end else begin
   start<=0;
   if(bvalid && bready)bvalid<=0;
   if(rvalid && rready)rvalid<=0;
   if(awvalid && awready)begin have_aw<=1;write_address<=awaddr;end
   if(wvalid && wready)begin have_w<=1;write_data<=wdata;write_strobe<=wstrb;end
   if(token_valid && busy)begin saved_token<=token;saved_logit<=logit;end
   if(engine_done && busy)begin busy<=0;done_flag<=1;error_flag<=engine_error;end
   if(waiting_stream && stream_ready)begin waiting_stream<=0;bvalid<=1;bresp<=0;end
   if(have_aw && have_w && !bvalid && !waiting_stream)begin
    have_aw<=0;have_w<=0;bvalid<=1;bresp<=0;
    if(write_strobe!=15 || write_address[1:0]!=0 || busy)bresp<=2;
    else if(write_address==0)begin
     if(write_data!=1 || !engine_ready) bresp<=2;
     else begin start<=1;busy<=1;done_flag<=0;error_flag<=0;end
    end else if(write_address==13'h010)index_reg<=write_data;
    else if(write_address>=13'h020 && write_address<=13'h02c)begin
     stream_kind<=write_address[3:2];waiting_stream<=1;bvalid<=0;
    end else if(write_address>=13'h100 && write_address<13'h200)begin
     for(i=0;i<64;i=i+1)if(write_address[7:2]==6'(i))configuration[i*32+:32]<=write_data;
    end else bresp<=2;
   end
   if(arvalid && arready)begin read_address<=araddr;read_phase<=1;end
   if(read_phase==1)read_phase<=2;
   if(read_phase==2)begin
    read_phase<=0;rvalid<=1;rdata<=0;rresp<=0;
    if(read_address[1:0]!=0)rresp<=2;
    else if(read_address==0)rdata<={28'd0,engine_ready,error_flag,done_flag,busy};
    else if(read_address==4)rdata<=IDENTITY;
    else if(read_address==8)rdata<={14'd0,saved_token};
    else if(read_address==12)rdata<=saved_logit;
    else if(read_address==13'h010)rdata<=index_reg;
    else if(read_address>=13'h030 && read_address<=13'h03c)rdata<=diagnostic[read_address[3:2]*32+:32];
    else if(read_address>=13'h100 && read_address<13'h200)rdata<=configuration[read_address[7:2]*32+:32];
    else if(read_address>=13'h1000)begin
     if(busy || !done_flag || error_flag)rresp<=2;else rdata<=result_read;
    end else rresp<=2;
   end
  end
 end
endmodule
