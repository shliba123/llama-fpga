`timescale 1ns/1ps
module Native16kPaths;
    logic clk = 0;
    always #2.5 clk = !clk;
    logic resetn = 0;
    logic [12:0] awaddr = 0;
    logic [31:0] wdata = 0;
    logic awvalid = 0, wvalid = 0;
    wire awready, wready, bvalid;
    wire [1:0] bresp;
    QwenPlatform #(.INT4(1), .HOST_DMA(1)) dut (
        .clk(clk), .resetn(resetn), .s_awaddr(awaddr), .s_awvalid(awvalid), .s_awready(awready),
        .s_wvalid(wvalid), .s_wready(wready), .s_wstrb(4'hf), .s_wdata(wdata),
        .s_bvalid(bvalid), .s_bready(1'b1), .s_bresp(bresp),
        .s_arvalid(1'b0), .s_araddr(13'd0), .s_rready(1'b1)
    );

    task automatic write_csr(input logic [12:0] address, input logic [31:0] data);
        @(negedge clk);
        while (!(awready && wready)) @(negedge clk);
        awaddr=address; wdata=data; awvalid=1; wvalid=1;
        @(posedge clk);
        if (!(awready && wready)) $fatal(1,"CSR write was not accepted");
        @(negedge clk);
        awvalid=0; wvalid=0;
        wait(bvalid);
        if (bresp != 0) $fatal(1,"CSR returned an error");
    endtask

    task automatic position(input logic [13:0] index);
        resetn=0;
        repeat(3) @(negedge clk);
        resetn=1;
        write_csr(13'h100, {10'd0,index,8'd2});
        wait(dut.compute.control.engine_ready);
        write_csr(13'h000, 1);
        repeat(3) @(negedge clk);
        if (dut.compute.decoder.position !== index) $fatal(1,"start position expected %d got %d",index,dut.compute.decoder.position);
    endtask

    logic [28:0] offset;
    logic select_bank;
    wire [39:0] logical0 = 40'h0800000000 + offset;
    wire [39:0] logical1 = 40'h0880000000 + offset;
    wire [39:0] physical0 = 40'h0020000000 + offset;
    wire [39:0] physical1 = 40'h0040000000 + offset;
    task automatic check_address(input logic [28:0] value);
        offset=value;
        for (int bank=0; bank<2; bank++) begin
            select_bank=1'(bank);
            #1;
            if (dut.m0_araddr !== physical0 || dut.m1_araddr !== physical0 ||
                dut.m0_awaddr !== physical0 || dut.m4_araddr !== physical1 ||
                dut.m5_araddr !== physical1 || dut.m4_awaddr !== physical1 ||
                dut.m2_araddr !== (select_bank ? physical1 : physical0))
                $fatal(1,"DDR address mismatch offset=%h bank=%d",value,bank);
        end
    endtask

    initial begin
        position(1023);
        position(1024);
        position(8192);
        position(16383);
        force dut.c_araddr={logical1, logical0};
        force dut.c_x_araddr={logical1, logical0};
        force dut.c_awaddr={logical1, logical0};
        force dut.c_p_araddr=select_bank ? logical1 : logical0;
        check_address(0);
        check_address(29'h0ffffff0);
        check_address(29'h10000000);
        check_address(29'h10000400);
        check_address(29'h1ffffff0);
        $display("NATIVE16K_PLATFORM_PATHS_PASS positions=1023,1024,8192,16383 AXI_address_outputs=7 bank_window_MiB=512");
        $finish;
    end
    initial begin #10000; $fatal(1,"CSR test timed out"); end
endmodule
