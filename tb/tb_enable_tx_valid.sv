// tb_enable_tx_valid.sv
// Self-checking test for CTRL.ENABLE and the TX stream handshake.
// Once tx_valid is high, it and tx_data must stay stable until tx_ready accepts
// the word, even if ENABLE is cleared. ENABLE may only stop the next word from
// being offered. A soft reset is still allowed to drop tx_valid.

`timescale 1ns / 1ps

module tb_enable_tx_valid;

    localparam logic [7:0] ADDR_CTRL    = 8'h00;
    localparam logic [7:0] ADDR_TX_DATA = 8'h14;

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
    /* verilator lint_off UNUSEDSIGNAL */
    wire [1:0]  s_axi_bresp;
    /* verilator lint_on UNUSEDSIGNAL */
    wire        s_axi_bvalid;
    reg         s_axi_bready  = 1'b0;
    reg  [7:0]  s_axi_araddr  = 8'h00;
    reg         s_axi_arvalid = 1'b0;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        s_axi_arready;
    wire [31:0] s_axi_rdata;
    wire [1:0]  s_axi_rresp;
    wire        s_axi_rvalid;
    /* verilator lint_on UNUSEDSIGNAL */
    reg         s_axi_rready  = 1'b0;

    wire        tx_valid;
    reg         tx_ready = 1'b0;
    wire [31:0] tx_data;
    reg         rx_valid = 1'b0;
    /* verilator lint_off UNUSEDSIGNAL */
    wire        rx_ready;
    wire        irq;
    /* verilator lint_on UNUSEDSIGNAL */
    reg  [31:0] rx_data  = 32'h0;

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

    // Stream checker: if tx_valid was high and tx_ready low at a rising pclk
    // edge, tx_valid must still be high and tx_data unchanged at the next edge.
    reg        v_d = 1'b0;
    reg        r_d = 1'b0;
    reg [31:0] d_d = 32'h0;
    reg        chk_en = 1'b0;
    always @(posedge pclk) begin
        if (chk_en && v_d && !r_d) begin
            if (tx_valid !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("FAIL [%0t] tx_valid dropped before tx_ready accepted the word", $time);
            end else if (tx_data !== d_d) begin
                fail_count = fail_count + 1;
                $display("FAIL [%0t] tx_data changed while tx_valid was waiting for tx_ready", $time);
            end else begin
                pass_count = pass_count + 1;
            end
        end
        v_d <= tx_valid;
        r_d <= tx_ready;
        d_d <= tx_data;
    end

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

    task automatic axi_write(input [7:0] addr, input [31:0] data);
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
            @(negedge aclk);
            s_axi_bready = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            s_axi_bready = 1'b0;
        end
    endtask

    task automatic reset_all;
        begin
            chk_en   = 1'b0;
            aresetn  = 1'b0;
            presetn  = 1'b0;
            tx_ready = 1'b0;
            repeat (5) @(posedge aclk);
            aresetn = 1'b1;
            presetn = 1'b1;
            repeat (6) @(posedge aclk);
            chk_en = 1'b1;
        end
    endtask

    // Accept one word and return it.
    task automatic accept_one(output [31:0] d, output ok);
        integer i;
        begin
            ok = 1'b0;
            @(negedge pclk);
            tx_ready = 1'b1;
            for (i = 0; i < 20 && !ok; i = i + 1) begin
                @(posedge pclk);
                if (tx_valid && tx_ready) begin
                    d  = tx_data;
                    ok = 1'b1;
                end
            end
            @(negedge pclk);
            tx_ready = 1'b0;
        end
    endtask

    reg [31:0] d;
    reg        ok;

    initial begin
        // ---- 1. clear ENABLE while a word is waiting, then accept it ----
        reset_all();
        axi_write(ADDR_TX_DATA, 32'hD1);
        axi_write(ADDR_TX_DATA, 32'hD2);
        repeat (8) @(posedge pclk);
        check(tx_valid === 1'b1 && tx_data === 32'hD1, "setup: D1 should be offered");

        axi_write(ADDR_CTRL, 32'h0000_0000); // ENABLE=0
        repeat (10) @(posedge pclk);
        check(tx_valid === 1'b1 && tx_data === 32'hD1, "pending word should stay offered after ENABLE is cleared");

        accept_one(d, ok);
        check(ok && d === 32'hD1, "pending word D1 should be accepted while disabled");
        repeat (6) @(posedge pclk);
        check(tx_valid === 1'b0, "next word D2 should not be offered while ENABLE is 0");

        axi_write(ADDR_CTRL, 32'h0000_0001); // ENABLE=1
        repeat (8) @(posedge pclk);
        check(tx_valid === 1'b1 && tx_data === 32'hD2, "D2 should be offered again after ENABLE is set");
        accept_one(d, ok);
        check(ok && d === 32'hD2, "D2 should be accepted after re-enable");

        // ---- 2. clear ENABLE with nothing offered: no new word is offered ----
        reset_all();
        axi_write(ADDR_CTRL, 32'h0000_0000); // ENABLE=0
        repeat (8) @(posedge pclk);
        axi_write(ADDR_TX_DATA, 32'hE1);
        repeat (10) @(posedge pclk);
        check(tx_valid === 1'b0, "word written while disabled should not be offered");
        axi_write(ADDR_CTRL, 32'h0000_0001);
        repeat (8) @(posedge pclk);
        check(tx_valid === 1'b1 && tx_data === 32'hE1, "word should be offered after ENABLE is set");

        // ---- 3. soft reset may drop a pending tx_valid ----
        reset_all();
        axi_write(ADDR_TX_DATA, 32'hF1);
        repeat (8) @(posedge pclk);
        check(tx_valid === 1'b1, "setup: F1 should be offered");
        chk_en = 1'b0; // soft reset is allowed to withdraw the word
        axi_write(ADDR_CTRL, 32'h0000_0003); // ENABLE=1, SOFT_RST=1
        repeat (30) @(posedge aclk);
        check(tx_valid === 1'b0, "soft reset should clear tx_valid");
        axi_write(ADDR_TX_DATA, 32'hF2);
        repeat (8) @(posedge pclk);
        chk_en = 1'b1;
        check(tx_valid === 1'b1 && tx_data === 32'hF2, "new word after soft reset should be offered");

        // ---- 4. clear ENABLE while tx_ready is high: words already accepted are
        // not offered again, and nothing is lost ----
        reset_all();
        axi_write(ADDR_TX_DATA, 32'hA1);
        axi_write(ADDR_TX_DATA, 32'hA2);
        repeat (8) @(posedge pclk);
        @(negedge pclk);
        tx_ready = 1'b1;
        axi_write(ADDR_CTRL, 32'h0000_0000);
        repeat (6) @(posedge pclk);
        @(negedge pclk);
        tx_ready = 1'b0;
        axi_write(ADDR_CTRL, 32'h0000_0001);
        repeat (8) @(posedge pclk);
        check(tx_valid === 1'b0, "TX FIFO should be empty after both words were accepted");
        axi_write(ADDR_TX_DATA, 32'hA3);
        accept_one(d, ok);
        check(ok && d === 32'hA3, "new word A3 should come out, old words must not repeat");

        repeat (4) @(posedge pclk);
        $display("-----------------------------------------");
        $display("tb_enable_tx_valid SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0)
            $fatal(1, "tb_enable_tx_valid FAILED");
        $finish;
    end

    initial begin
        #200000;
        $fatal(1, "tb_enable_tx_valid timeout");
    end

endmodule
