// tb_axi4lite_subsystem.sv
// Full self-checking testbench for axi4lite_async_fifo_top.
// Verifies CSRs, WSTRB byte-masking, AXI4-Lite handshake modes & backpressure,
// SLVERR error paths, sticky W1C flags, IRQ behavior, soft reset, and randomized
// end-to-end loopback traffic across 3 mismatched clock ratios with protocol
// assertions and functional coverage reporting.

`timescale 1ns / 1ps

module tb_axi4lite_subsystem;

    localparam int ADDR_WIDTH      = 8;
    localparam int DATA_WIDTH      = 32;
    localparam int FIFO_ADDR_WIDTH = 4;
    localparam int FIFO_DEPTH      = (1 << FIFO_ADDR_WIDTH);

    // Register offsets
    localparam logic [7:0] ADDR_CTRL       = 8'h00;
    localparam logic [7:0] ADDR_STATUS     = 8'h04;
    localparam logic [7:0] ADDR_FIFO_LEVEL = 8'h08;
    localparam logic [7:0] ADDR_INT_EN     = 8'h0C;
    localparam logic [7:0] ADDR_INT_STATUS = 8'h10;
    localparam logic [7:0] ADDR_TX_DATA    = 8'h14;
    localparam logic [7:0] ADDR_RX_DATA    = 8'h18;
    localparam logic [7:0] ADDR_SCRATCH    = 8'h1C;
    localparam logic [7:0] ADDR_VERSION    = 8'h20;

    localparam logic [1:0] RESP_OKAY   = 2'b00;
    localparam logic [1:0] RESP_SLVERR = 2'b10;

    // Clocks & resets
    logic aclk    = 1'b0;
    logic pclk    = 1'b0;
    logic aresetn = 1'b0;
    logic presetn = 1'b0;

    real aclk_half = 5.0;   // 100 MHz
    real pclk_half = 13.5;  // ~37 MHz

    always #(aclk_half) aclk = ~aclk;
    always #(pclk_half) pclk = ~pclk;

    // AXI4-Lite signals
    logic [ADDR_WIDTH-1:0] s_axi_awaddr  = '0;
    logic                  s_axi_awvalid = 1'b0;
    logic                  s_axi_awready;

    logic [DATA_WIDTH-1:0] s_axi_wdata   = '0;
    logic [3:0]            s_axi_wstrb   = 4'hF;
    logic                  s_axi_wvalid  = 1'b0;
    logic                  s_axi_wready;

    logic [1:0]            s_axi_bresp;
    logic                  s_axi_bvalid;
    logic                  s_axi_bready  = 1'b0;

    logic [ADDR_WIDTH-1:0] s_axi_araddr  = '0;
    logic                  s_axi_arvalid = 1'b0;
    logic                  s_axi_arready;

    logic [DATA_WIDTH-1:0] s_axi_rdata;
    logic [1:0]            s_axi_rresp;
    logic                  s_axi_rvalid;
    logic                  s_axi_rready  = 1'b0;

    // Peripheral-side stream signals (pclk domain)
    logic                  tx_valid;
    logic                  tx_ready = 1'b0;
    logic [DATA_WIDTH-1:0] tx_data;

    logic                  rx_valid = 1'b0;
    logic                  rx_ready;
    logic [DATA_WIDTH-1:0] rx_data  = '0;

    logic                  irq;

    // DUT instance
    axi4lite_async_fifo_top #(
        .ADDR_WIDTH      (ADDR_WIDTH),
        .DATA_WIDTH      (DATA_WIDTH),
        .FIFO_ADDR_WIDTH (FIFO_ADDR_WIDTH)
    ) dut (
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

    // -------------------------------------------------------------------------
    // Peripheral loopback model (pclk domain) with optional random backpressure
    // -------------------------------------------------------------------------
    logic        periph_loopback_en = 1'b0;
    logic        periph_rand_bp     = 1'b0;
    logic        pbuf_full          = 1'b0;
    logic [31:0] pbuf_data          = 32'h0;

    // Deterministic PRNG for peripheral backpressure
    logic [31:0] p_prng = 32'h2468_ACE1;
    function automatic logic [31:0] next_p_rand();
        logic [31:0] x;
        x = p_prng;
        x = x ^ (x << 13);
        x = x ^ (x >> 17);
        x = x ^ (x << 5);
        p_prng = x;
        return x;
    endfunction

    logic p_take_en = 1'b1;
    logic p_send_en = 1'b1;

    always @(posedge pclk or negedge presetn) begin
        logic [31:0] r;
        if (!presetn) begin
            pbuf_full <= 1'b0;
            pbuf_data <= 32'h0;
            p_take_en <= 1'b1;
            p_send_en <= 1'b1;
        end else if (!periph_loopback_en) begin
            pbuf_full <= 1'b0;
            p_take_en <= 1'b0;
            p_send_en <= 1'b0;
        end else begin
            if (periph_rand_bp) begin
                r = next_p_rand();
                p_take_en <= (r[1:0] != 2'b00);
                p_send_en <= (r[3:2] != 2'b00);
            end else begin
                p_take_en <= 1'b1;
                p_send_en <= 1'b1;
            end

            // Pop from holding buffer into RX FIFO
            if (pbuf_full && rx_valid && rx_ready) begin
                if (tx_valid && tx_ready) begin
                    pbuf_full <= 1'b1;
                    pbuf_data <= tx_data;
                end else begin
                    pbuf_full <= 1'b0;
                end
            end else if (!pbuf_full && tx_valid && tx_ready) begin
                pbuf_full <= 1'b1;
                pbuf_data <= tx_data;
            end
        end
    end

    // Drive peripheral ports when loopback is enabled; otherwise directed tests drive them
    logic        dir_tx_ready = 1'b0;
    logic        dir_rx_valid = 1'b0;
    logic [31:0] dir_rx_data  = 32'h0;

    always @(*) begin
        if (periph_loopback_en) begin
            rx_valid = pbuf_full && p_send_en;
            rx_data  = pbuf_data;
            tx_ready = p_take_en && (!pbuf_full || (rx_valid && rx_ready));
        end else begin
            tx_ready = dir_tx_ready;
            rx_valid = dir_rx_valid;
            rx_data  = dir_rx_data;
        end
    end

    // -------------------------------------------------------------------------
    // Scoreboard, counters, and functional coverage bins
    // -------------------------------------------------------------------------
    int pass_count   = 0;
    int fail_count   = 0;
    int assert_count = 0;

    // Functional coverage counters (24 bins)
    int cov_wr_simul        = 0;
    int cov_wr_aw_first     = 0;
    int cov_wr_w_first      = 0;
    int cov_bready_stall    = 0;
    int cov_rready_stall    = 0;
    int cov_clk_fast2slow   = 0;
    int cov_clk_slow2fast   = 0;
    int cov_clk_same        = 0;
    int cov_tx_full         = 0;
    int cov_tx_empty        = 0;
    int cov_rx_full         = 0;
    int cov_rx_empty        = 0;
    int cov_soft_rst        = 0;
    int cov_wstrb_full      = 0;
    int cov_wstrb_byte      = 0;
    int cov_wstrb_half      = 0;
    int cov_wstrb_zero      = 0;
    int cov_slverr_unmapped = 0;
    int cov_slverr_ro_wo    = 0;
    int cov_slverr_tx_ovf   = 0;
    int cov_slverr_rx_udf   = 0;
    int cov_irq_assert      = 0;
    int cov_irq_clear       = 0;
    int cov_w1c_clear       = 0;

    // Deterministic master PRNG
    logic [31:0] m_prng = 32'hCAFE_BABE;
    function automatic logic [31:0] next_m_rand();
        logic [31:0] x;
        x = m_prng;
        x = x ^ (x << 13);
        x = x ^ (x >> 17);
        x = x ^ (x << 5);
        m_prng = x;
        return x;
    endfunction

    task automatic check(input logic cond, input string msg);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("FAIL [%0t]: %s", $time, msg);
        end
    endtask

    // -------------------------------------------------------------------------
    // Continuous AXI4-Lite & FIFO protocol assertions
    // -------------------------------------------------------------------------
    logic       prev_bvalid = 1'b0;
    logic [1:0] prev_bresp  = 2'b00;
    logic       prev_rvalid = 1'b0;
    logic [31:0] prev_rdata = 32'h0;
    logic [1:0] prev_rresp  = 2'b00;

    always @(posedge aclk) begin
        if (!aresetn) begin
            prev_bvalid <= 1'b0;
            prev_rvalid <= 1'b0;
        end else begin
            assert_count = assert_count + 1;

            // B-channel stability while stalled
            if (prev_bvalid) begin
                if (!s_axi_bvalid) begin
                    fail_count = fail_count + 1;
                    $display("ASSERT FAIL [%0t]: BVALID dropped before BREADY", $time);
                end
                if (s_axi_bresp !== prev_bresp) begin
                    fail_count = fail_count + 1;
                    $display("ASSERT FAIL [%0t]: BRESP changed while BVALID stalled", $time);
                end
            end

            // R-channel stability while stalled
            if (prev_rvalid) begin
                if (!s_axi_rvalid) begin
                    fail_count = fail_count + 1;
                    $display("ASSERT FAIL [%0t]: RVALID dropped before RREADY", $time);
                end
                if (s_axi_rdata !== prev_rdata || s_axi_rresp !== prev_rresp) begin
                    fail_count = fail_count + 1;
                    $display("ASSERT FAIL [%0t]: RDATA/RRESP changed while RVALID stalled", $time);
                end
            end

            // Valid response codes only
            if (s_axi_bvalid && (s_axi_bresp !== RESP_OKAY && s_axi_bresp !== RESP_SLVERR)) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: Illegal BRESP=%b", $time, s_axi_bresp);
            end
            if (s_axi_rvalid && (s_axi_rresp !== RESP_OKAY && s_axi_rresp !== RESP_SLVERR)) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: Illegal RRESP=%b", $time, s_axi_rresp);
            end

            // No X on key control outputs
            if (s_axi_bvalid === 1'bx || s_axi_rvalid === 1'bx || irq === 1'bx) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: X detected on AXI/IRQ output", $time);
            end

            prev_bvalid <= s_axi_bvalid && !s_axi_bready;
            prev_bresp  <= s_axi_bresp;
            prev_rvalid <= s_axi_rvalid && !s_axi_rready;
            prev_rdata  <= s_axi_rdata;
            prev_rresp  <= s_axi_rresp;
        end
    end

    always @(posedge pclk) begin
        if (presetn) begin
            assert_count = assert_count + 1;
            if (tx_valid === 1'bx || rx_ready === 1'bx) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: X detected on pclk stream control", $time);
            end
        end
    end

    // -------------------------------------------------------------------------
    // AXI4-Lite Master BFM tasks
    // mode: 0 = simultaneous AW+W, 1 = AW before W, 2 = W before AW
    // -------------------------------------------------------------------------
    task automatic axi_write(
        input  logic [7:0]  addr,
        input  logic [31:0] data,
        input  logic [3:0]  strb,
        input  int          mode,
        input  int          bready_delay,
        output logic [1:0]  resp
    );
        int i;
        if (mode == 0)      cov_wr_simul    = cov_wr_simul + 1;
        else if (mode == 1) cov_wr_aw_first = cov_wr_aw_first + 1;
        else                cov_wr_w_first  = cov_wr_w_first + 1;

        if (bready_delay > 0) cov_bready_stall = cov_bready_stall + 1;

        if (mode == 0) begin
            // Simultaneous AW and W
            @(negedge aclk);
            s_axi_awaddr  = addr;
            s_axi_awvalid = 1'b1;
            s_axi_wdata   = data;
            s_axi_wstrb   = strb;
            s_axi_wvalid  = 1'b1;
            s_axi_bready  = (bready_delay == 0);
            @(posedge aclk);
            while (!s_axi_awready || !s_axi_wready) @(posedge aclk);
            @(negedge aclk);
            s_axi_awvalid = 1'b0;
            s_axi_wvalid  = 1'b0;
        end else if (mode == 1) begin
            // AW arrives first, W arrives 2 cycles later
            @(negedge aclk);
            s_axi_awaddr  = addr;
            s_axi_awvalid = 1'b1;
            s_axi_wvalid  = 1'b0;
            s_axi_bready  = 1'b0;
            @(posedge aclk);
            while (!s_axi_awready) @(posedge aclk);
            @(negedge aclk);
            s_axi_awvalid = 1'b0;
            repeat (2) @(posedge aclk);
            @(negedge aclk);
            s_axi_wdata   = data;
            s_axi_wstrb   = strb;
            s_axi_wvalid  = 1'b1;
            s_axi_bready  = (bready_delay == 0);
            @(posedge aclk);
            while (!s_axi_wready) @(posedge aclk);
            @(negedge aclk);
            s_axi_wvalid  = 1'b0;
        end else begin
            // W arrives first, AW arrives 2 cycles later
            @(negedge aclk);
            s_axi_wdata   = data;
            s_axi_wstrb   = strb;
            s_axi_wvalid  = 1'b1;
            s_axi_awvalid = 1'b0;
            s_axi_bready  = 1'b0;
            @(posedge aclk);
            while (!s_axi_wready) @(posedge aclk);
            @(negedge aclk);
            s_axi_wvalid  = 1'b0;
            repeat (2) @(posedge aclk);
            @(negedge aclk);
            s_axi_awaddr  = addr;
            s_axi_awvalid = 1'b1;
            s_axi_bready  = (bready_delay == 0);
            @(posedge aclk);
            while (!s_axi_awready) @(posedge aclk);
            @(negedge aclk);
            s_axi_awvalid = 1'b0;
        end

        // Wait for BVALID
        while (!s_axi_bvalid) @(posedge aclk);
        if (bready_delay > 0) begin
            for (i = 0; i < bready_delay; i = i + 1) @(posedge aclk);
            @(negedge aclk);
            s_axi_bready = 1'b1;
            @(posedge aclk);
        end
        resp = s_axi_bresp;
        @(negedge aclk);
        s_axi_bready = 1'b0;
    endtask

    task automatic axi_read(
        input  logic [7:0]  addr,
        input  int          rready_delay,
        output logic [31:0] data,
        output logic [1:0]  resp
    );
        int i;
        if (rready_delay > 0) cov_rready_stall = cov_rready_stall + 1;

        @(negedge aclk);
        s_axi_araddr  = addr;
        s_axi_arvalid = 1'b1;
        s_axi_rready  = (rready_delay == 0);
        @(posedge aclk);
        while (!s_axi_arready) @(posedge aclk);
        @(negedge aclk);
        s_axi_arvalid = 1'b0;

        while (!s_axi_rvalid) @(posedge aclk);
        if (rready_delay > 0) begin
            for (i = 0; i < rready_delay; i = i + 1) @(posedge aclk);
            @(negedge aclk);
            s_axi_rready = 1'b1;
            @(posedge aclk);
        end
        data = s_axi_rdata;
        resp = s_axi_rresp;
        @(negedge aclk);
        s_axi_rready = 1'b0;
    endtask

    task automatic apply_system_reset();
        periph_loopback_en = 1'b0;
        periph_rand_bp     = 1'b0;
        dir_tx_ready       = 1'b0;
        dir_rx_valid       = 1'b0;
        dir_rx_data        = 32'h0;
        s_axi_awvalid      = 1'b0;
        s_axi_wvalid       = 1'b0;
        s_axi_bready       = 1'b0;
        s_axi_arvalid      = 1'b0;
        s_axi_rready       = 1'b0;
        aresetn            = 1'b0;
        presetn            = 1'b0;
        repeat (5) @(posedge aclk);
        repeat (5) @(posedge pclk);
        aresetn = 1'b1;
        presetn = 1'b1;
        repeat (4) @(posedge aclk);
        repeat (4) @(posedge pclk);
    endtask

    // -------------------------------------------------------------------------
    // Randomized end-to-end loopback stress task
    // -------------------------------------------------------------------------
    task automatic run_loopback_stress(
        input real   a_half,
        input real   p_half,
        input int    num_words,
        input int    ratio_id,
        input string label
    );
        logic [31:0] sb_q [0:255];
        int sb_head;
        int sb_tail;
        int sent;
        int recvd;
        int guard;
        logic [31:0] st;
        logic [31:0] rd;
        logic [1:0]  rsp;
        logic [31:0] rnd;
        logic [31:0] wval;
        int wmode;
        int bdel;
        int rdel;

        aclk_half = a_half;
        pclk_half = p_half;
        apply_system_reset();

        periph_loopback_en = 1'b1;
        periph_rand_bp     = 1'b1;

        if (ratio_id == 0)      cov_clk_fast2slow = cov_clk_fast2slow + 1;
        else if (ratio_id == 1) cov_clk_slow2fast = cov_clk_slow2fast + 1;
        else                    cov_clk_same      = cov_clk_same + 1;

        sb_head = 0;
        sb_tail = 0;
        sent    = 0;
        recvd   = 0;
        guard   = 0;

        while (recvd < num_words && guard < num_words * 60) begin
            guard = guard + 1;
            axi_read(ADDR_STATUS, 0, st, rsp);
            check(rsp == RESP_OKAY, {label, ": STATUS read OKAY"});

            if (st[0]) cov_tx_full  = cov_tx_full + 1;
            if (st[1]) cov_tx_empty = cov_tx_empty + 1;
            if (st[2]) cov_rx_full  = cov_rx_full + 1;
            if (st[3]) cov_rx_empty = cov_rx_empty + 1;

            rnd = next_m_rand();

            // Push a new word into TX_DATA if not full and not yet done sending
            if (sent < num_words && !st[0] && (rnd[0] == 1'b1 || st[3])) begin
                wval  = {8'(ratio_id), 8'(sent), rnd[15:0]};
                wmode = rnd[3:2] % 3;
                bdel  = (rnd[5:4] == 2'b11) ? 2 : 0;
                axi_write(ADDR_TX_DATA, wval, 4'hF, wmode, bdel, rsp);
                check(rsp == RESP_OKAY, {label, ": TX_DATA write OKAY"});
                sb_q[sb_tail] = wval;
                sb_tail = (sb_tail + 1) & 255;
                sent = sent + 1;
            end

            // Pop a word from RX_DATA if non-empty
            if (!st[3]) begin
                rdel = (rnd[7:6] == 2'b11) ? 2 : 0;
                axi_read(ADDR_RX_DATA, rdel, rd, rsp);
                check(rsp == RESP_OKAY, {label, ": RX_DATA read OKAY"});
                check(rd === sb_q[sb_head], {label, ": loopback data match"});
                sb_head = (sb_head + 1) & 255;
                recvd = recvd + 1;
            end
        end

        check(recvd == num_words, {label, ": received all words"});
        periph_loopback_en = 1'b0;
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------
    initial begin
        logic [31:0] rdata;
        logic [1:0]  resp;
        int i;
        int bins_hit;
        int total_bins;

`ifndef VERILATOR
        $dumpfile("results/axi4lite_cdc.vcd");
        $dumpvars(0, tb_axi4lite_subsystem);
`endif

        $display("=== Starting tb_axi4lite_subsystem ===");

        // ---------------------------------------------------------------------
        // 1. Reset defaults & CSR checks
        // ---------------------------------------------------------------------
        apply_system_reset();

        axi_read(ADDR_VERSION, 0, rdata, resp);
        check(resp == RESP_OKAY && rdata == 32'h0001_0000, "VERSION reset value");

        axi_read(ADDR_CTRL, 0, rdata, resp);
        check(resp == RESP_OKAY && rdata == 32'h0000_0001, "CTRL reset value");

        axi_read(ADDR_STATUS, 0, rdata, resp);
        check(resp == RESP_OKAY && rdata == 32'h0000_000A, "STATUS reset value (TX_EMPTY & RX_EMPTY)");
        cov_tx_empty = cov_tx_empty + 1;
        cov_rx_empty = cov_rx_empty + 1;

        axi_read(ADDR_FIFO_LEVEL, 0, rdata, resp);
        check(resp == RESP_OKAY && rdata == 32'h0000_0000, "FIFO_LEVEL reset value");

        // ---------------------------------------------------------------------
        // 2. WSTRB byte-masking & handshake corner cases (AW-first, W-first, stalls)
        // ---------------------------------------------------------------------
        axi_write(ADDR_SCRATCH, 32'h1122_3344, 4'b1111, 0, 0, resp);
        cov_wstrb_full = cov_wstrb_full + 1;
        check(resp == RESP_OKAY, "SCRATCH full write OKAY");

        axi_read(ADDR_SCRATCH, 3, rdata, resp);
        check(resp == RESP_OKAY && rdata == 32'h1122_3344, "SCRATCH readback with RREADY stall");

        // Byte 0 write (AW before W + BREADY stall)
        axi_write(ADDR_SCRATCH, 32'hFFFF_FFAA, 4'b0001, 1, 3, resp);
        cov_wstrb_byte = cov_wstrb_byte + 1;
        check(resp == RESP_OKAY, "SCRATCH byte0 write (AW-first + BREADY stall)");
        axi_read(ADDR_SCRATCH, 0, rdata, resp);
        check(rdata == 32'h1122_33AA, "SCRATCH byte0 mask check");

        // Upper half-word write (W before AW)
        axi_write(ADDR_SCRATCH, 32'hBEEF_0000, 4'b1100, 2, 0, resp);
        cov_wstrb_half = cov_wstrb_half + 1;
        check(resp == RESP_OKAY, "SCRATCH upper half-word write (W-first)");
        axi_read(ADDR_SCRATCH, 0, rdata, resp);
        check(rdata == 32'hBEEF_33AA, "SCRATCH upper half-word mask check");

        // Zero WSTRB (must leave SCRATCH unchanged)
        axi_write(ADDR_SCRATCH, 32'h0000_0000, 4'b0000, 0, 0, resp);
        cov_wstrb_zero = cov_wstrb_zero + 1;
        check(resp == RESP_OKAY, "SCRATCH zero WSTRB OKAY");
        axi_read(ADDR_SCRATCH, 0, rdata, resp);
        check(rdata == 32'hBEEF_33AA, "SCRATCH unchanged on WSTRB=0");

        // ---------------------------------------------------------------------
        // 3. SLVERR checks: unmapped address, RO/WO violations
        // ---------------------------------------------------------------------
        axi_write(8'hFC, 32'h1234_5678, 4'hF, 0, 0, resp);
        check(resp == RESP_SLVERR, "Unmapped write returns SLVERR");
        cov_slverr_unmapped = cov_slverr_unmapped + 1;

        axi_read(8'hFC, 0, rdata, resp);
        check(resp == RESP_SLVERR, "Unmapped read returns SLVERR");
        cov_slverr_unmapped = cov_slverr_unmapped + 1;

        axi_write(ADDR_VERSION, 32'h9999_9999, 4'hF, 0, 0, resp);
        check(resp == RESP_SLVERR, "Write to RO VERSION returns SLVERR");
        cov_slverr_ro_wo = cov_slverr_ro_wo + 1;

        axi_read(ADDR_TX_DATA, 0, rdata, resp);
        check(resp == RESP_SLVERR, "Read from WO TX_DATA returns SLVERR");
        cov_slverr_ro_wo = cov_slverr_ro_wo + 1;

        axi_write(ADDR_RX_DATA, 32'hAAAA_5555, 4'hF, 0, 0, resp);
        check(resp == RESP_SLVERR, "Write to RO RX_DATA returns SLVERR");
        cov_slverr_ro_wo = cov_slverr_ro_wo + 1;

        // ---------------------------------------------------------------------
        // 4. TX overflow, RX underflow, sticky W1C flags, and IRQ
        // ---------------------------------------------------------------------
        // Keep peripheral tx_ready = 0 so TX FIFO fills completely
        dir_tx_ready = 1'b0;
        for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
            axi_write(ADDR_TX_DATA, 32'h1000_0000 + i, 4'hF, i % 3, 0, resp);
            check(resp == RESP_OKAY, "Fill TX FIFO OKAY");
        end

        axi_read(ADDR_STATUS, 0, rdata, resp);
        check(rdata[0] == 1'b1 && rdata[1] == 1'b0, "STATUS shows TX_FULL=1, TX_EMPTY=0");
        cov_tx_full = cov_tx_full + 1;

        axi_read(ADDR_FIFO_LEVEL, 0, rdata, resp);
        check(rdata[4:0] == FIFO_DEPTH[4:0], "FIFO_LEVEL TX_LEVEL == 16");

        // Overflow write -> SLVERR + sticky TX_OVERFLOW
        axi_write(ADDR_TX_DATA, 32'hDEAD_0001, 4'hF, 0, 0, resp);
        check(resp == RESP_SLVERR, "Write to full TX FIFO returns SLVERR");
        cov_slverr_tx_ovf = cov_slverr_tx_ovf + 1;

        // Enable TX_OVERFLOW IRQ (bit 2)
        axi_write(ADDR_INT_EN, 32'h0000_0004, 4'hF, 0, 0, resp);
        @(posedge aclk);
        check(irq == 1'b1, "IRQ asserted on TX_OVERFLOW");
        cov_irq_assert = cov_irq_assert + 1;

        // W1C clear TX_OVERFLOW (STATUS bit 4)
        axi_write(ADDR_STATUS, 32'h0000_0010, 4'hF, 0, 0, resp);
        cov_w1c_clear = cov_w1c_clear + 1;
        @(posedge aclk);
        check(irq == 1'b0, "IRQ cleared after W1C on TX_OVERFLOW");
        cov_irq_clear = cov_irq_clear + 1;

        // Read empty RX FIFO -> SLVERR + sticky RX_UNDERFLOW
        axi_read(ADDR_RX_DATA, 0, rdata, resp);
        check(resp == RESP_SLVERR, "Read from empty RX FIFO returns SLVERR");
        cov_slverr_rx_udf = cov_slverr_rx_udf + 1;

        axi_write(ADDR_INT_EN, 32'h0000_0008, 4'hF, 0, 0, resp);
        @(posedge aclk);
        check(irq == 1'b1, "IRQ asserted on RX_UNDERFLOW");
        cov_irq_assert = cov_irq_assert + 1;

        axi_write(ADDR_STATUS, 32'h0000_0020, 4'hF, 0, 0, resp);
        cov_w1c_clear = cov_w1c_clear + 1;
        @(posedge aclk);
        check(irq == 1'b0, "IRQ cleared after W1C on RX_UNDERFLOW");
        cov_irq_clear = cov_irq_clear + 1;

        // ---------------------------------------------------------------------
        // 5. Soft reset clears TX FIFO cleanly + fill RX FIFO to full check
        // ---------------------------------------------------------------------
        axi_write(ADDR_CTRL, 32'h0000_0003, 4'hF, 0, 0, resp); // ENABLE=1, SOFT_RST=1
        cov_soft_rst = cov_soft_rst + 1;
        check(resp == RESP_OKAY, "CTRL SOFT_RST write OKAY");
        repeat (8) @(posedge aclk);
        repeat (6) @(posedge pclk);

        axi_read(ADDR_STATUS, 0, rdata, resp);
        check(rdata[0] == 1'b0 && rdata[1] == 1'b1, "SOFT_RST emptied TX FIFO");
        axi_read(ADDR_FIFO_LEVEL, 0, rdata, resp);
        check(rdata[4:0] == 5'd0, "SOFT_RST cleared TX_LEVEL to 0");

        // Push 16 words from peripheral into RX FIFO to hit RX_FULL & RX_NOT_EMPTY IRQ
        axi_write(ADDR_INT_EN, 32'h0000_0001, 4'hF, 0, 0, resp); // RX_NOT_EMPTY_IE
        for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
            @(negedge pclk);
            dir_rx_valid = 1'b1;
            dir_rx_data  = 32'hC000_0000 + i;
            @(posedge pclk);
            while (!rx_ready) @(posedge pclk);
        end
        @(negedge pclk);
        dir_rx_valid = 1'b0;

        repeat (6) @(posedge aclk);
        check(irq == 1'b1, "IRQ asserted on RX_NOT_EMPTY");
        axi_read(ADDR_STATUS, 0, rdata, resp);
        check(rdata[2] == 1'b1 && rdata[3] == 1'b0, "STATUS shows RX_FULL=1, RX_EMPTY=0");
        cov_rx_full = cov_rx_full + 1;

        for (i = 0; i < FIFO_DEPTH; i = i + 1) begin
            axi_read(ADDR_RX_DATA, 0, rdata, resp);
            check(resp == RESP_OKAY && rdata == (32'hC000_0000 + i), "RX FIFO full-drain data match");
        end
        @(posedge aclk);
        check(irq == 1'b0, "IRQ deasserted after RX FIFO drained");

        // ---------------------------------------------------------------------
        // 6. Randomized end-to-end loopback across 3 clock ratios
        // ---------------------------------------------------------------------
        run_loopback_stress(5.0,  13.5, 64, 0, "Loopback_100M_37M");
        run_loopback_stress(12.5, 4.4,  64, 1, "Loopback_40M_114M");
        run_loopback_stress(5.0,  5.0,  64, 2, "Loopback_100M_100M");

        // ---------------------------------------------------------------------
        // Functional coverage report
        // ---------------------------------------------------------------------
        total_bins = 24;
        bins_hit   = 0;
        if (cov_wr_simul        > 0) bins_hit = bins_hit + 1;
        if (cov_wr_aw_first     > 0) bins_hit = bins_hit + 1;
        if (cov_wr_w_first      > 0) bins_hit = bins_hit + 1;
        if (cov_bready_stall    > 0) bins_hit = bins_hit + 1;
        if (cov_rready_stall    > 0) bins_hit = bins_hit + 1;
        if (cov_clk_fast2slow   > 0) bins_hit = bins_hit + 1;
        if (cov_clk_slow2fast   > 0) bins_hit = bins_hit + 1;
        if (cov_clk_same        > 0) bins_hit = bins_hit + 1;
        if (cov_tx_full         > 0) bins_hit = bins_hit + 1;
        if (cov_tx_empty        > 0) bins_hit = bins_hit + 1;
        if (cov_rx_full         > 0) bins_hit = bins_hit + 1;
        if (cov_rx_empty        > 0) bins_hit = bins_hit + 1;
        if (cov_soft_rst        > 0) bins_hit = bins_hit + 1;
        if (cov_wstrb_full      > 0) bins_hit = bins_hit + 1;
        if (cov_wstrb_byte      > 0) bins_hit = bins_hit + 1;
        if (cov_wstrb_half      > 0) bins_hit = bins_hit + 1;
        if (cov_wstrb_zero      > 0) bins_hit = bins_hit + 1;
        if (cov_slverr_unmapped > 0) bins_hit = bins_hit + 1;
        if (cov_slverr_ro_wo    > 0) bins_hit = bins_hit + 1;
        if (cov_slverr_tx_ovf   > 0) bins_hit = bins_hit + 1;
        if (cov_slverr_rx_udf   > 0) bins_hit = bins_hit + 1;
        if (cov_irq_assert      > 0) bins_hit = bins_hit + 1;
        if (cov_irq_clear       > 0) bins_hit = bins_hit + 1;
        if (cov_w1c_clear       > 0) bins_hit = bins_hit + 1;

        $display("-----------------------------------------");
        $display("FUNCTIONAL COVERAGE REPORT (%0d/%0d bins hit):", bins_hit, total_bins);
        $display("  Handshake : simul=%0d aw_first=%0d w_first=%0d bstall=%0d rstall=%0d",
                 cov_wr_simul, cov_wr_aw_first, cov_wr_w_first, cov_bready_stall, cov_rready_stall);
        $display("  ClkRatios : fast2slow=%0d slow2fast=%0d same=%0d",
                 cov_clk_fast2slow, cov_clk_slow2fast, cov_clk_same);
        $display("  FIFO      : tx_full=%0d tx_empty=%0d rx_full=%0d rx_empty=%0d soft_rst=%0d",
                 cov_tx_full, cov_tx_empty, cov_rx_full, cov_rx_empty, cov_soft_rst);
        $display("  WSTRB     : full=%0d byte=%0d half=%0d zero=%0d",
                 cov_wstrb_full, cov_wstrb_byte, cov_wstrb_half, cov_wstrb_zero);
        $display("  Errors    : unmapped=%0d ro_wo=%0d tx_ovf=%0d rx_udf=%0d",
                 cov_slverr_unmapped, cov_slverr_ro_wo, cov_slverr_tx_ovf, cov_slverr_rx_udf);
        $display("  IRQ/W1C   : irq_assert=%0d irq_clear=%0d w1c_clear=%0d",
                 cov_irq_assert, cov_irq_clear, cov_w1c_clear);
        $display("-----------------------------------------");
        $display("tb_axi4lite_subsystem SUMMARY: %0d passed, %0d failed (%0d assertion checks)",
                 pass_count, fail_count, assert_count);
        $display("-----------------------------------------");

        if (fail_count != 0 || bins_hit != total_bins) begin
            $fatal(1, "tb_axi4lite_subsystem FAILED");
        end
        $finish;
    end

endmodule
