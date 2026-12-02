`timescale 1ns/1ps
// One 256-element native K or V head. The DMA fills one vector buffer while
// attention consumes the previous complete vector. Reset is coordinated with AXI.
module QwenKvCacheFp32 #(parameter integer CONTEXT_BITS=10)(
    input logic clk, reset, start, output logic start_ready, input logic store,
    input logic [39:0] base_address, input logic [CONTEXT_BITS-1:0] token_index,
    input logic load_valid, output logic load_ready,
    input logic [7:0] load_index, input logic [31:0] load_data,
    output logic out_valid, input logic out_ready, output logic [31:0] out_data,
    output logic [CONTEXT_BITS-1:0] out_token, output logic [7:0] out_index,
    output logic done, error,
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
    typedef enum logic [2:0] {IDLE, CHECK, SELECT_BUFFER, ISSUE, TRANSFER, WAIT_OUTPUT, DRAIN_ERROR} command_t;
    typedef enum logic [1:0] {WAIT_BUFFER, LOAD_WORD, SEND} stream_t;
    command_t command;
    stream_t stream;
    logic write_command;
    logic [39:0] base, dma_address;
    logic [CONTEXT_BITS-1:0] last_position, fetch_position, send_position;
    logic [7:0] dimension;
    logic [5:0] next_word_index;
    logic [127:0] next_word, output_word;
    wire [40:0] end_address = {1'b0, base} + (41'(last_position) << 10) + 41'd1023;

    wire dma_ready, dma_done, dma_error, dma_write_valid;
    wire [5:0] dma_write_index, dma_read_index;
    wire [127:0] dma_write_data;
    logic [127:0] dma_read_data;
    logic [1:0] filled;

    assign start_ready = command == IDLE && dma_ready && !reset;
    assign load_ready = command == IDLE && !start && !reset;
    assign out_valid = stream == SEND && !reset;
    assign out_index = dimension;
    assign out_token = send_position;
    assign out_data = output_word[dimension[1:0]*32 +: 32];

    wire accepted = out_valid && out_ready;
    wire release_buffer = accepted && dimension == 8'd255;
    wire transfer_complete = command == TRANSFER && dma_done;

    // Each array has one writer address and one synchronous reader address.
    // The store buffer may be filled in any scalar index order while idle.
    (* ram_style="block" *) logic [127:0] store_words[0:63];
    (* ram_style="block" *) logic [127:0] read_words[0:127];
    for (genvar lane=0; lane<4; lane++) begin : store_lanes
        always_ff @(posedge clk)
            if (load_valid && load_ready && load_index[1:0] == 2'(lane))
                store_words[load_index[7:2]][32*lane +: 32] <= load_data;
    end
    always_ff @(posedge clk) begin
        dma_read_data <= store_words[dma_read_index];
        if (dma_write_valid && !reset)
            read_words[{fetch_position[0], dma_write_index}] <= dma_write_data;
        next_word <= read_words[{send_position[0], next_word_index}];
    end

    for (genvar bank=0; bank<2; bank++) begin : occupied
        always_ff @(posedge clk) begin
            if (reset || command == IDLE)
                filled[bank] <= 1'b0;
            else if (transfer_complete && !write_command && !dma_error && fetch_position[0] == 1'(bank))
                filled[bank] <= 1'b1;
            else if (release_buffer && send_position[0] == 1'(bank))
                filled[bank] <= 1'b0;
        end
    end

    QwenStateDmaWide #(.BURSTS(4)) dma(
        .clk, .reset, .start(command == ISSUE), .start_ready(dma_ready),
        .store(write_command), .base_address(dma_address), .done(dma_done), .error(dma_error),
        .local_write_valid(dma_write_valid), .local_write_ready(1'b1),
        .local_write_index(dma_write_index), .local_write_data(dma_write_data),
        .local_read_index(dma_read_index), .local_read_data(dma_read_data),
        .arvalid, .arready, .araddr, .arlen, .arsize, .arburst, .rvalid, .rready, .rdata, .rlast, .rresp,
        .awvalid, .awready, .awaddr, .awlen, .awsize, .awburst, .wvalid, .wready, .wdata, .wstrb,
        .wlast, .bvalid, .bready, .bresp
    );

    always_ff @(posedge clk) begin
        if (reset) begin
            command <= IDLE;
            write_command <= 0;
            base <= 0;
            dma_address <= 0;
            last_position <= 0;
            fetch_position <= 0;
            done <= 0;
            error <= 0;
        end else begin
            done <= 0;
            case (command)
                IDLE: if (start && start_ready) begin
                    write_command <= store;
                    base <= base_address;
                    last_position <= token_index;
                    fetch_position <= store ? token_index : '0;
                    error <= 0;
                    command <= CHECK;
                end
                CHECK: if (base[7:0] != 0 || end_address[40]) begin
                    error <= 1;
                    done <= 1;
                    command <= IDLE;
                end else command <= SELECT_BUFFER;
                SELECT_BUFFER: if (write_command || !filled[fetch_position[0]]) begin
                    dma_address <= base + (40'(fetch_position) << 10);
                    command <= ISSUE;
                end
                ISSUE: if (dma_ready) command <= TRANSFER;
                TRANSFER: if (dma_done) begin
                    if (write_command) begin
                        error <= dma_error;
                        done <= 1;
                        command <= IDLE;
                    end else if (dma_error)
                        command <= DRAIN_ERROR;
                    else if (fetch_position == last_position)
                        command <= WAIT_OUTPUT;
                    else begin
                        fetch_position <= fetch_position + 1'b1;
                        command <= SELECT_BUFFER;
                    end
                end
                WAIT_OUTPUT: if (release_buffer && send_position == last_position) begin
                    done <= 1;
                    command <= IDLE;
                end
                DRAIN_ERROR: if (filled == 0) begin
                    error <= 1;
                    done <= 1;
                    command <= IDLE;
                end
                default: command <= IDLE;
            endcase
        end
    end

    always_ff @(posedge clk) begin
        if (reset || command == IDLE) begin
            stream <= WAIT_BUFFER;
            send_position <= 0;
            dimension <= 0;
            next_word_index <= 0;
        end else case (stream)
            WAIT_BUFFER: if (filled[send_position[0]]) stream <= LOAD_WORD;
            LOAD_WORD: begin
                output_word <= next_word;
                next_word_index <= 1;
                stream <= SEND;
            end
            SEND: if (accepted) begin
                dimension <= dimension + 1'b1;
                if (dimension == 8'd255) begin
                    send_position <= send_position + 1'b1;
                    next_word_index <= 0;
                    stream <= WAIT_BUFFER;
                end else if (dimension[1:0] == 2'd3) begin
                    output_word <= next_word;
                    next_word_index <= next_word_index + 1'b1;
                end
            end
            default: stream <= WAIT_BUFFER;
        endcase
    end
endmodule
