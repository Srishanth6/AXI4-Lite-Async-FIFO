// tb_tx_partial_wstrb.sv
// Self-checking test for partial WSTRB writes to the TX_DATA register.
// TX_DATA is a word-wide FIFO port, so any write with WSTRB != 4'b1111 must
// return SLVERR, must not push a word, and must not set TX_OVERFLOW.
// A full-word write is checked afterwards to make sure normal pushes still work.
// The same checks are repeated while the TX FIFO is full.

`timescale 1ns / 1ps

module tb_tx_partial_wstrb;

    localparam logic [7:0] ADDR_STATUS     = 8'h04;
    localparam logic [7:0] ADDR_FIFO_LEVEL = 8'h08;
    localparam logic [7:0] ADDR_TX_DATA    = 8'h14;

    localparam logic [1:0] RESP_OKAY   = 2'b00;
    localparam logic [1:0] RESP_SLVERR = 2'b10;

    reg         aclk    = 1'b0;
    reg         pclk    = 1'b0;
    reg         aresetn = 1'b0;
    reg         presetn = 1'b0;

    reg  [7:0]  s_axi_awaddr  = 8'h00;
    reg         s_axi_awvalid = 1'b0;
    wire        s_axi_awready;
    reg  [31:0] s_axi_wdata   = 32'h0;
    reg  [3:0]  s_axi_wstrb   = 4'h0;
    reg         s_axi_wvalid  = 1'b0;
    wire        s_axi_wready;
    wire [1:0]  s_axi_bresp;
    wire        s_axi_bvalid;
    reg         s_axi_bready  = 1'b0;
    reg  [7:0]  s_axi_araddr  = 8'h00;
    reg         s_axi_arvalid = 1'b0;
    wire        s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    reg         s_axi_rready  = 1'b0;

    /* verilator lint_off UNUSEDSIGNAL */
    wire        tx_valid;
    reg         tx_ready = 1'b0;
    wire [31:0] tx_data;
    reg         rx_valid = 1'b0;
    wire        rx_ready;
    reg  [31:0] rx_data  = 32'h0;
    wire        irq;
    /* verilator lint_on UNUSEDSIGNAL */

    integer pass_count = 0;
    integer fail_count = 0;

    // aclk = 100 MHz, pclk about 71 MHz
    real aclk_half = 5.0;
    real pclk_half = 7.0;
    always #(aclk_half) aclk = ~aclk;
    always #(pclk_half) pclk = ~pclk;

    axi4lite_async_fifo_top dut (
        .aclk          (aclk),
        .aresetn       (aresetn),
        .pclk          (pclk),
        .presetn       (presetn),
        .s_axi_awaddr  (s_axi_awaddr),
        .s_axi_awvalid (s_axi_awvalid),
        .s_axi_awready (s_axi_awready),
        .s_axi_wdata   (s_axi_wdata),
        .s_axi_wstrb   (s_axi_wstrb),
        .s_axi_wvalid  (s_axi_wvalid),
        .s_axi_wready  (s_axi_wready),
        .s_axi_bresp   (s_axi_bresp),
        .s_axi_bvalid  (s_axi_bvalid),
        .s_axi_bready  (s_axi_bready),
        .s_axi_araddr  (s_axi_araddr),
        .s_axi_arvalid (s_axi_arvalid),
        .s_axi_arready (s_axi_arready),
        .s_axi_rdata   (s_axi_rdata),
        .s_axi_rresp   (s_axi_rresp),
        .s_axi_rvalid  (s_axi_rvalid),
        .s_axi_rready  (s_axi_rready),
        .tx_valid      (tx_valid),
        .tx_ready      (tx_ready),
        .tx_data       (tx_data),
        .rx_valid      (rx_valid),
        .rx_ready      (rx_ready),
        .rx_data       (rx_data),
        .irq           (irq)
    );

    task automatic check(input cond, input [8*80-1:0] msg);
        begin
            if (cond) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                $display("FAIL [%0t] %0s", $time, msg);
            end
        end
    endtask

    task automatic axi_write(
        input  [7:0]  addr,
        input  [31:0] data,
        input  [3:0]  strb,
        output [1:0]  resp
    );
        begin
            @(negedge aclk);
            s_axi_awaddr  = addr;
            s_axi_wdata   = data;
            s_axi_wstrb   = strb;
            s_axi_awvalid = 1'b1;
            s_axi_wvalid  = 1'b1;
            s_axi_bready  = 1'b0;

            @(posedge aclk);
            while (!(s_axi_awready && s_axi_wready))
                @(posedge aclk);

            @(negedge aclk);
            s_axi_awvalid = 1'b0;
            s_axi_wvalid  = 1'b0;

            while (!s_axi_bvalid)
                @(posedge aclk);
            resp = s_axi_bresp;

            @(negedge aclk);
            s_axi_bready = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            s_axi_bready = 1'b0;
        end
    endtask

    task automatic axi_read(
        input  [7:0]  addr,
        output [31:0] data,
        output [1:0]  resp
    );
        begin
            @(negedge aclk);
            s_axi_araddr  = addr;
            s_axi_arvalid = 1'b1;
            s_axi_rready  = 1'b0;

            @(posedge aclk);
            while (!s_axi_arready)
                @(posedge aclk);

            @(negedge aclk);
            s_axi_arvalid = 1'b0;

            while (!s_axi_rvalid)
                @(posedge aclk);
            data = s_axi_rdata;
            resp = s_axi_rresp;

            @(negedge aclk);
            s_axi_rready = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            s_axi_rready = 1'b0;
        end
    endtask

    // Partial write, then confirm the TX level and TX_OVERFLOW did not change.
    task automatic partial_write_rejected(
        input [3:0] strb,
        input [4:0] exp_level,
        input       exp_ovf
    );
        reg [1:0]  resp;
        reg [31:0] rd;
        begin
            axi_write(ADDR_TX_DATA, 32'hCAFE_BABE, strb, resp);
            check(resp === RESP_SLVERR, "partial TX_DATA write should return SLVERR");

            axi_read(ADDR_FIFO_LEVEL, rd, resp);
            check(resp === RESP_OKAY && rd[4:0] === exp_level && rd[31:5] === 27'd0,
                  "partial TX_DATA write changed the TX FIFO level");

            axi_read(ADDR_STATUS, rd, resp);
            check(resp === RESP_OKAY && rd[4] === exp_ovf && rd[31:6] === 26'd0,
                  "partial TX_DATA write changed TX_OVERFLOW");
        end
    endtask

    reg [1:0]  resp;
    reg [31:0] rd;
    reg [3:0]  masks [0:4];
    integer    i;

    initial begin
        masks[0] = 4'b0001;
        masks[1] = 4'b0011;
        masks[2] = 4'b1100;
        masks[3] = 4'b1110;
        masks[4] = 4'b0000;

        repeat (5) @(posedge aclk);
        aresetn = 1'b1;
        presetn = 1'b1;
        repeat (5) @(posedge aclk);

        // TX FIFO starts empty, overflow flag clear.
        for (i = 0; i < 5; i = i + 1)
            partial_write_rejected(masks[i], 5'd0, 1'b0);

        axi_write(ADDR_TX_DATA, 32'h1234_5678, 4'b1111, resp);
        check(resp === RESP_OKAY, "full-word TX_DATA write should return OKAY");
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[4:0] === 5'd1, "full-word TX_DATA write should push one word");

        // Fill the TX FIFO (peripheral tx_ready stays low) and set overflow
        // with one extra full-word write.
        for (i = 1; i < 16; i = i + 1) begin
            axi_write(ADDR_TX_DATA, 32'h2000_0000 + i, 4'b1111, resp);
            check(resp === RESP_OKAY, "filling TX_DATA write should return OKAY");
        end
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[4:0] === 5'd16, "TX FIFO should be full");

        axi_write(ADDR_TX_DATA, 32'hDEAD_0001, 4'b1111, resp);
        check(resp === RESP_SLVERR, "full-word write to a full TX FIFO should return SLVERR");
        axi_read(ADDR_STATUS, rd, resp);
        check(rd[4] === 1'b1, "full-word write to a full TX FIFO should set TX_OVERFLOW");

        // Clear TX_OVERFLOW, then partial writes while full must leave it clear.
        axi_write(ADDR_STATUS, 32'h0000_0010, 4'b0001, resp);
        axi_read(ADDR_STATUS, rd, resp);
        check(rd[4] === 1'b0, "W1C should clear TX_OVERFLOW");

        for (i = 0; i < 5; i = i + 1)
            partial_write_rejected(masks[i], 5'd16, 1'b0);

        $display("-----------------------------------------");
        $display("tb_tx_partial_wstrb SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        $display("-----------------------------------------");
        if (fail_count != 0)
            $fatal(1, "tb_tx_partial_wstrb FAILED");
        $display("PASS: partial TX_DATA writes return SLVERR with no push and no overflow");
        $finish;
    end

    initial begin
        #200_000;
        $fatal(1, "tb_tx_partial_wstrb timeout");
    end

endmodule
