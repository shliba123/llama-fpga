`timescale 1ns/1ps
// Linear-state reads use the same AXI ID for all contiguous, in-order bursts.
module QwenLinearStateDma #(parameter BURSTS=256, parameter BW=$clog2(BURSTS)) (
    input logic clk, reset, start, output logic start_ready, input logic store,
    input logic [39:0] base_address, output logic done, error,
    output logic local_write_valid, input logic local_write_ready,
    output logic [BW+3:0] local_write_index, output logic [127:0] local_write_data,
    output logic [BW+3:0] local_read_index, input logic [127:0] local_read_data,
    output logic arvalid, input logic arready, output logic [39:0] araddr,
    output logic [7:0] arlen, output logic [2:0] arsize, output logic [1:0] arburst,
    input logic rvalid, output logic rready, input logic [127:0] rdata,
    input logic rlast, input logic [1:0] rresp,
    output logic awvalid, input logic awready, output logic [39:0] awaddr,
    output logic [7:0] awlen, output logic [2:0] awsize, output logic [1:0] awburst,
    output logic wvalid, input logic wready, output logic [127:0] wdata,
    output logic [15:0] wstrb, output logic wlast,
    input logic bvalid, output logic bready, input logic [1:0] bresp
);
    typedef enum logic [1:0] {IDLE, CHECK_ADDRESS, READ_BURSTS} phase_t;
    phase_t phase;
    logic [39:0] address;
    logic [BW-1:0] issued_index, received_index;
    logic [3:0] beat;
    logic [2:0] pending;
    logic all_issued, read_command, read_done, read_error;
    wire write_ready, write_done, write_error;
    assign start_ready = phase == IDLE && write_ready && !reset;
    wire begin_command = start && start_ready;
    assign done = read_done || write_done;
    assign error = read_command ? read_error : write_error;
    assign araddr = address;
    assign arlen = 8'd15;
    assign arsize = 3'd4;
    assign arburst = 2'b01;
    assign arvalid = phase == READ_BURSTS && !all_issued && pending < 3'd4;
    assign rready = phase == READ_BURSTS && pending != 0 && local_write_ready;
    assign local_write_valid = phase == READ_BURSTS && pending != 0 && rvalid;
    assign local_write_data = rdata;
    assign local_write_index = {received_index, beat};
    wire issued = arvalid && arready;
    wire accepted = rvalid && rready;
    wire retired = accepted && beat == 4'd15;

    QwenStateDmaWide #(.BURSTS(BURSTS), .BW(BW)) writes (
        .clk, .reset, .start(begin_command && store), .start_ready(write_ready),
        .store(1'b1), .base_address, .done(write_done), .error(write_error),
        .local_write_valid(), .local_write_ready(1'b0), .local_write_index(), .local_write_data(),
        .local_read_index, .local_read_data,
        .arvalid(), .arready(1'b0), .araddr(), .arlen(), .arsize(), .arburst(),
        .rvalid(1'b0), .rready(), .rdata('0), .rlast(1'b0), .rresp('0),
        .awvalid, .awready, .awaddr, .awlen, .awsize, .awburst,
        .wvalid, .wready, .wdata, .wstrb, .wlast, .bvalid, .bready, .bresp
    );

    always_ff @(posedge clk) begin
        if (reset) begin
            phase <= IDLE;
            address <= 0;
            issued_index <= 0;
            received_index <= 0;
            beat <= 0;
            pending <= 0;
            all_issued <= 0;
            read_command <= 0;
            read_done <= 0;
            read_error <= 0;
        end else begin
            read_done <= 0;
            if (begin_command) read_command <= !store;
            case (phase)
                IDLE: if (begin_command && !store) begin
                    address <= base_address;
                    issued_index <= 0;
                    received_index <= 0;
                    beat <= 0;
                    pending <= 0;
                    all_issued <= 0;
                    read_error <= 0;
                    phase <= CHECK_ADDRESS;
                end
                CHECK_ADDRESS: begin
                    if (address[7:0] != 0 || address > (40'hffffffffff - 40'(BURSTS*256-1))) begin
                        read_error <= 1;
                        read_done <= 1;
                        phase <= IDLE;
                    end else phase <= READ_BURSTS;
                end
                READ_BURSTS: begin
                    if (issued) begin
                        address <= address + 40'd256;
                        issued_index <= issued_index + 1'b1;
                        if (issued_index == BW'(BURSTS-1)) all_issued <= 1;
                    end
                    case ({issued, retired})
                        2'b10: pending <= pending + 1'b1;
                        2'b01: pending <= pending - 1'b1;
                        default: ;
                    endcase
                    if (accepted) begin
                        beat <= beat + 1'b1;
                        if (rresp != 0 || rlast != (beat == 4'd15)) read_error <= 1;
                    end
                    if (retired) begin
                        received_index <= received_index + 1'b1;
                        if (received_index == BW'(BURSTS-1)) begin
                            read_done <= 1;
                            phase <= IDLE;
                        end
                    end
                end
                default: phase <= IDLE;
            endcase
        end
    end
endmodule
