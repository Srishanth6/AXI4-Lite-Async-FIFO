// tb_domain_reset.sv
// Self-checking test for resetting only one clock domain.
// A reset on aresetn or on presetn alone must clear both sides of both FIFOs,
// otherwise the pointers get out of step and old or uninitialized words appear.
// Also checks that a soft reset still works after a single-domain reset.

`timescale 1ns / 1ps

module tb_domain_reset;

    localparam logic [7:0] ADDR_CTRL       = 8'h00;
    localparam logic [7:0] ADDR_FIFO_LEVEL = 8'h08;
    localparam logic [7:0] ADDR_TX_DATA    = 8'h14;
    localparam logic [7:0] ADDR_RX_DATA    = 8'h18;

    localparam logic [1:0] RESP_OKAY = 2'b00;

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

    wire        tx_valid;
    reg         tx_ready = 1'b0;
    wire [31:0] tx_data;
    reg         rx_valid = 1'b0;
    wire        rx_ready;
    reg  [31:0] rx_data  = 32'h0;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        irq;
    /* verilator lint_on UNUSEDSIGNAL */

    integer pass_count = 0;
    integer fail_count = 0;

    always #5 aclk = ~aclk;
    always #7 pclk = ~pclk;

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

    task automatic check(input cond, input [8*90-1:0] msg);
        begin
            if (cond) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                $display("FAIL [%0t] %0s", $time, msg);
            end
        end
    endtask

    task automatic axi_write(input [7:0] addr, input [31:0] data, output [1:0] resp);
        begin
            @(negedge aclk);
            s_axi_awaddr  = addr;
            s_axi_wdata   = data;
            s_axi_wstrb   = 4'hF;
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

    task automatic axi_read(input [7:0] addr, output [31:0] data, output [1:0] resp);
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

    task automatic reset_all;
        begin
            aresetn  = 1'b0;
            presetn  = 1'b0;
            tx_ready = 1'b0;
            rx_valid = 1'b0;
            repeat (5) @(posedge aclk);
            aresetn = 1'b1;
            presetn = 1'b1;
            repeat (6) @(posedge aclk);
        end
    endtask

    task automatic presetn_pulse;
        begin
            @(negedge pclk);
            presetn = 1'b0;
            repeat (3) @(posedge pclk);
            @(negedge pclk);
            presetn = 1'b1;
            repeat (12) @(posedge aclk);
        end
    endtask

    task automatic aresetn_pulse;
        begin
            @(negedge aclk);
            aresetn = 1'b0;
            repeat (3) @(posedge aclk);
            @(negedge aclk);
            aresetn = 1'b1;
            repeat (12) @(posedge pclk);
            repeat (6) @(posedge aclk);
        end
    endtask

    // Take up to max_n words from the TX stream, stop after 40 pclk cycles.
    reg [31:0] got [0:31];
    integer    n_got;
    integer    n_unknown;
    task automatic drain_tx(input integer max_n);
        integer i;
        begin
            n_got     = 0;
            n_unknown = 0;
            @(negedge pclk);
            tx_ready = 1'b1;
            for (i = 0; i < 40 && n_got < max_n; i = i + 1) begin
                @(posedge pclk);
                if (tx_valid && tx_ready) begin
                    got[n_got] = tx_data;
                    if (^tx_data === 1'bx)
                        n_unknown = n_unknown + 1;
                    n_got = n_got + 1;
                end
            end
            @(negedge pclk);
            tx_ready = 1'b0;
        end
    endtask

    task automatic rx_push(input [31:0] d);
        begin
            @(negedge pclk);
            rx_data  = d;
            rx_valid = 1'b1;
            @(posedge pclk);
            while (!rx_ready)
                @(posedge pclk);
            @(negedge pclk);
            rx_valid = 1'b0;
        end
    endtask

    reg [1:0]  resp;
    reg [31:0] rd;
    integer    i;

    initial begin
        // ---- 1. presetn only, after writing and draining 3 TX words ----
        reset_all();
        axi_write(ADDR_TX_DATA, 32'hA1, resp);
        axi_write(ADDR_TX_DATA, 32'hA2, resp);
        axi_write(ADDR_TX_DATA, 32'hA3, resp);
        drain_tx(3);
        check(n_got == 3 && got[0] === 32'hA1 && got[2] === 32'hA3, "setup: 3 TX words should drain");
        repeat (6) @(posedge aclk);
        presetn_pulse();
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[4:0] === 5'd0, "presetn-only reset: TX level should be 0");
        drain_tx(8);
        check(n_got == 0, "presetn-only reset: old TX words came out again");

        // a fresh word after the reset must go through normally
        axi_write(ADDR_TX_DATA, 32'hB7, resp);
        drain_tx(1);
        check(n_got == 1 && got[0] === 32'hB7, "TX word written after presetn-only reset should come out");

        // ---- 2. aresetn only, after writing and draining 3 TX words ----
        reset_all();
        axi_write(ADDR_TX_DATA, 32'hA1, resp);
        axi_write(ADDR_TX_DATA, 32'hA2, resp);
        axi_write(ADDR_TX_DATA, 32'hA3, resp);
        drain_tx(3);
        repeat (6) @(posedge aclk);
        aresetn_pulse();
        drain_tx(20);
        check(n_got == 0, "aresetn-only reset: TX FIFO offered words that were already read");
        check(n_unknown == 0, "aresetn-only reset: TX FIFO offered uninitialized words");
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[4:0] === 5'd0, "aresetn-only reset: TX level should be 0");

        axi_write(ADDR_TX_DATA, 32'hC5, resp);
        drain_tx(1);
        check(n_got == 1 && got[0] === 32'hC5, "TX word written after aresetn-only reset should come out");

        // ---- 3. RX FIFO, presetn only, after pushing and reading 3 words ----
        reset_all();
        rx_push(32'hD1);
        rx_push(32'hD2);
        rx_push(32'hD3);
        repeat (6) @(posedge aclk);
        for (i = 0; i < 3; i = i + 1)
            axi_read(ADDR_RX_DATA, rd, resp);
        check(rd === 32'hD3, "setup: 3 RX words should be read back");
        presetn_pulse();
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[20:16] === 5'd0, "presetn-only reset: RX level should be 0");

        // ---- 4. RX FIFO, aresetn only, with 3 words still in it ----
        reset_all();
        rx_push(32'hE1);
        rx_push(32'hE2);
        rx_push(32'hE3);
        repeat (6) @(posedge aclk);
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[20:16] === 5'd3, "setup: RX level should be 3");
        aresetn_pulse();
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[20:16] === 5'd0, "aresetn-only reset: RX level should be 0");
        rx_push(32'hE4);
        repeat (6) @(posedge aclk);
        axi_read(ADDR_RX_DATA, rd, resp);
        check(resp === RESP_OKAY && rd === 32'hE4, "RX word pushed after aresetn-only reset should be read back");

        // ---- 5. soft reset still works after a single-domain reset ----
        reset_all();
        presetn_pulse();
        axi_write(ADDR_TX_DATA, 32'hF1, resp);
        axi_write(ADDR_TX_DATA, 32'hF2, resp);
        axi_write(ADDR_CTRL, 32'h0000_0003, resp); // ENABLE=1, SOFT_RST=1
        repeat (30) @(posedge aclk);
        axi_read(ADDR_FIFO_LEVEL, rd, resp);
        check(rd[4:0] === 5'd0, "soft reset after presetn-only reset should clear the TX FIFO");
        axi_write(ADDR_TX_DATA, 32'hF3, resp);
        drain_tx(1);
        check(n_got == 1 && got[0] === 32'hF3, "TX word written after soft reset should come out");

        $display("-----------------------------------------");
        $display("tb_domain_reset SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0)
            $fatal(1, "tb_domain_reset FAILED");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "tb_domain_reset timeout");
    end

endmodule
