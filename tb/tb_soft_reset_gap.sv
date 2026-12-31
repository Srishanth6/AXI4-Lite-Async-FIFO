// tb_soft_reset_gap.sv
// Self-checking test for TX_DATA / RX_DATA accesses right after a soft reset.
// soft_busy drops a couple of aclk cycles before the reset synchronizer releases
// the aclk side of the FIFOs. A TX_DATA write in that gap must not be lost
// silently: it is either stored, or rejected with SLVERR. A rejected write in
// that gap must not set TX_OVERFLOW, because the FIFO is not full. A real overflow
// must still set TX_OVERFLOW.
// The same is checked for an RX_DATA read that would pop a word.

`timescale 1ns / 1ps

module tb_soft_reset_gap;

    localparam logic [7:0] ADDR_CTRL       = 8'h00;
    localparam logic [7:0] ADDR_STATUS     = 8'h04;
    localparam logic [7:0] ADDR_FIFO_LEVEL = 8'h08;
    localparam logic [7:0] ADDR_TX_DATA    = 8'h14;
    localparam logic [7:0] ADDR_RX_DATA    = 8'h18;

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

    task automatic axi_write(
        input  [7:0]  addr,
        input  [31:0] data,
        output [1:0]  resp
    );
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

    task automatic reset_all;
        begin
            aresetn = 1'b0;
            presetn = 1'b0;
            rx_valid = 1'b0;
            repeat (5) @(posedge aclk);
            aresetn = 1'b1;
            presetn = 1'b1;
            repeat (6) @(posedge aclk);
        end
    endtask

    // Start a soft reset and wait until CTRL[1] (soft busy) reads back 0.
    // Uses the internal busy flag so the write can be issued on the first
    // cycle after it drops, which is where the gap is.
    task automatic soft_reset_and_wait;
        reg [1:0] resp;
        begin
            axi_write(ADDR_CTRL, 32'h0000_0003, resp); // ENABLE=1, SOFT_RST=1
            @(posedge aclk);
            while (dut.soft_busy)
                @(posedge aclk);
        end
    endtask

    // Push one word into the RX FIFO from the peripheral side.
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

    reg [1:0]  wresp, rresp;
    reg [31:0] rd;
    integer    k;
    integer    gap_rejected = 0;
    integer    gap_stored   = 0;

    initial begin
        // ---- TX_DATA write k cycles after soft_busy drops ----
        for (k = 0; k < 6; k = k + 1) begin
            reset_all();
            soft_reset_and_wait();
            repeat (k) @(posedge aclk);

            axi_write(ADDR_TX_DATA, 32'hCAFE_0000 + k, wresp);
            repeat (8) @(posedge aclk);
            axi_read(ADDR_FIFO_LEVEL, rd, rresp);

            if (wresp === RESP_OKAY) begin
                // Accepted: the word must really be in the FIFO.
                check(rd[4:0] === 5'd1, "TX_DATA write returned OKAY but the word was not stored");
                if (k == 0) gap_stored = gap_stored + 1;
            end else begin
                // Rejected: nothing stored, and TX_OVERFLOW must stay clear because
                // the FIFO was not full.
                check(wresp === RESP_SLVERR, "rejected TX_DATA write should return SLVERR");
                check(rd[4:0] === 5'd0, "rejected TX_DATA write should not change the level");
                axi_read(ADDR_STATUS, rd, rresp);
                check(rd[4] === 1'b0, "TX_DATA write rejected in the reset gap must not set TX_OVERFLOW");
                gap_rejected = gap_rejected + 1;
            end
        end
        $display("TX_DATA: %0d writes rejected with SLVERR, %0d stored in the first cycle", gap_rejected, gap_stored);

        // After the reset is fully done, a normal write must be accepted.
        reset_all();
        soft_reset_and_wait();
        repeat (6) @(posedge aclk);
        axi_write(ADDR_TX_DATA, 32'h1234_5678, wresp);
        repeat (4) @(posedge aclk);
        axi_read(ADDR_FIFO_LEVEL, rd, rresp);
        check(wresp === RESP_OKAY && rd[4:0] === 5'd1, "normal TX_DATA write after soft reset should be stored");

        // A write while the soft reset is still busy is also rejected by reset,
        // and must not set TX_OVERFLOW.
        reset_all();
        axi_write(ADDR_CTRL, 32'h0000_0003, wresp);
        axi_write(ADDR_TX_DATA, 32'h55AA_0001, wresp);
        axi_read(ADDR_STATUS, rd, rresp);
        check(wresp === RESP_SLVERR, "TX_DATA write while soft reset is busy should return SLVERR");
        check(rd[4] === 1'b0, "TX_DATA write while soft reset is busy must not set TX_OVERFLOW");

        // A write while only presetn is low holds both FIFO sides in reset.
        reset_all();
        presetn = 1'b0;
        repeat (4) @(posedge aclk);
        axi_write(ADDR_TX_DATA, 32'h55AA_0002, wresp);
        axi_read(ADDR_STATUS, rd, rresp);
        check(wresp === RESP_SLVERR, "TX_DATA write while presetn is low should return SLVERR");
        check(rd[4] === 1'b0, "TX_DATA write while presetn is low must not set TX_OVERFLOW");
        presetn = 1'b1;
        repeat (6) @(posedge aclk);

        // Real overflow: fill the TX FIFO, then one more full-word write.
        reset_all();
        axi_write(ADDR_CTRL, 32'h0000_0001, wresp); // ENABLE=1, no soft reset
        tx_ready = 1'b0;
        for (k = 0; k < 16; k = k + 1)
            axi_write(ADDR_TX_DATA, 32'hA000_0000 + k, wresp);
        axi_read(ADDR_STATUS, rd, rresp);
        check(rd[0] === 1'b1, "TX FIFO should be full after 16 writes");
        check(rd[4] === 1'b0, "TX_OVERFLOW should be clear before the overflow write");
        axi_write(ADDR_TX_DATA, 32'hBEEF_0000, wresp);
        axi_read(ADDR_STATUS, rd, rresp);
        check(wresp === RESP_SLVERR, "TX_DATA write into a full FIFO should return SLVERR");
        check(rd[4] === 1'b1, "TX_DATA write into a full FIFO must set TX_OVERFLOW");

        // ---- RX_DATA read in the same gap ----
        // Put a word in the RX FIFO, soft reset (which empties it), then push a
        // new word and read RX_DATA right after soft_busy drops. If the read is
        // accepted while the aclk side is still in reset, the pop is lost.
        for (k = 0; k < 4; k = k + 1) begin
            reset_all();
            soft_reset_and_wait();
            rx_push(32'hABCD_0000 + k);
            repeat (6) @(posedge aclk);
            repeat (k) @(posedge aclk);
            axi_read(ADDR_RX_DATA, rd, rresp);
            if (rresp === RESP_OKAY) begin
                check(rd === (32'hABCD_0000 + k), "RX_DATA read returned OKAY with wrong data");
            end else begin
                // Rejected as empty: the word must still be there afterwards.
                repeat (4) @(posedge aclk);
                axi_read(ADDR_FIFO_LEVEL, rd, wresp);
                check(rd[20:16] === 5'd1, "RX_DATA read returned SLVERR but the word disappeared");
            end
        end

        $display("-----------------------------------------");
        $display("tb_soft_reset_gap SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0)
            $fatal(1, "tb_soft_reset_gap FAILED");
        $finish;
    end

endmodule
