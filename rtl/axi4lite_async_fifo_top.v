// axi4lite_async_fifo_top.v
// Top-level AXI4-Lite peripheral subsystem with dual-clock TX and RX Async FIFOs,
// synchronized resets, control/status registers (CSRs), sticky error flags, and IRQ.

`timescale 1ns / 1ps

module axi4lite_async_fifo_top #(
    parameter ADDR_WIDTH      = 8,
    parameter DATA_WIDTH      = 32,
    parameter FIFO_ADDR_WIDTH = 4
) (
    // AXI4-Lite clock & active-low reset
    input  wire                      aclk,
    input  wire                      aresetn,

    // Peripheral clock & active-low reset
    input  wire                      pclk,
    input  wire                      presetn,

    // AXI4-Lite Slave Interface
    input  wire [ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output wire                      s_axi_awready,

    input  wire [DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output wire                      s_axi_wready,

    output wire [1:0]                s_axi_bresp,
    output wire                      s_axi_bvalid,
    input  wire                      s_axi_bready,

    input  wire [ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output wire                      s_axi_arready,

    output wire [DATA_WIDTH-1:0]     s_axi_rdata,
    output wire [1:0]                s_axi_rresp,
    output wire                      s_axi_rvalid,
    input  wire                      s_axi_rready,

    // Peripheral-side TX stream (pclk domain: bus -> peripheral)
    output wire                      tx_valid,
    input  wire                      tx_ready,
    output wire [DATA_WIDTH-1:0]     tx_data,

    // Peripheral-side RX stream (pclk domain: peripheral -> bus)
    input  wire                      rx_valid,
    output wire                      rx_ready,
    input  wire [DATA_WIDTH-1:0]     rx_data,

    // Level-sensitive interrupt output (aclk domain)
    output wire                      irq
);
    // Register byte offsets
    localparam [ADDR_WIDTH-1:0] ADDR_CTRL       = 8'h00;
    localparam [ADDR_WIDTH-1:0] ADDR_STATUS     = 8'h04;
    localparam [ADDR_WIDTH-1:0] ADDR_FIFO_LEVEL = 8'h08;
    localparam [ADDR_WIDTH-1:0] ADDR_INT_EN     = 8'h0C;
    localparam [ADDR_WIDTH-1:0] ADDR_INT_STATUS = 8'h10;
    localparam [ADDR_WIDTH-1:0] ADDR_TX_DATA    = 8'h14;
    localparam [ADDR_WIDTH-1:0] ADDR_RX_DATA    = 8'h18;
    localparam [ADDR_WIDTH-1:0] ADDR_SCRATCH    = 8'h1C;
    localparam [ADDR_WIDTH-1:0] ADDR_VERSION    = 8'h20;

    localparam [31:0] IP_VERSION = 32'h0001_0000; // v1.0
    localparam [FIFO_ADDR_WIDTH:0] FIFO_DEPTH = (1 << FIFO_ADDR_WIDTH);

    // -------------------------------------------------------------------------
    // Internal CSR bus from AXI4-Lite slave
    // -------------------------------------------------------------------------
    wire                      reg_wr_en;
    wire [ADDR_WIDTH-1:0]     reg_wr_addr;
    wire [DATA_WIDTH-1:0]     reg_wr_data;
    wire [(DATA_WIDTH/8)-1:0] reg_wr_strb;
    reg                       reg_wr_err;

    wire                      reg_rd_en;
    wire [ADDR_WIDTH-1:0]     reg_rd_addr;
    reg  [DATA_WIDTH-1:0]     reg_rd_data;
    reg                       reg_rd_err;

    axi4lite_slave #(
        .ADDR_WIDTH (ADDR_WIDTH),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_axi_slave (
        .aclk          (aclk),
        .aresetn       (aresetn),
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
        .reg_wr_en     (reg_wr_en),
        .reg_wr_addr   (reg_wr_addr),
        .reg_wr_data   (reg_wr_data),
        .reg_wr_strb   (reg_wr_strb),
        .reg_wr_err    (reg_wr_err),
        .reg_rd_en     (reg_rd_en),
        .reg_rd_addr   (reg_rd_addr),
        .reg_rd_data   (reg_rd_data),
        .reg_rd_err    (reg_rd_err)
    );

    // -------------------------------------------------------------------------
    // Control, status, interrupt, and scratch registers (aclk domain)
    // -------------------------------------------------------------------------
    reg        ctrl_enable;
    reg        soft_req_lvl;
    reg        soft_busy;
    reg        soft_pending;
    reg        soft_ack_lvl;
    reg [1:0]  soft_pclk_hold;
    reg [3:0]  int_en;
    reg        tx_overflow;
    reg        rx_underflow;
    reg [31:0] scratch_reg;

    wire soft_ack_sync;
    wire soft_req_sync;
    wire pclk_soft_rst;

    // soft_rst_active stays high in the aclk domain until the level handshake
    // has fully returned, so the request cannot be missed across clock ratios.
    wire soft_busy_pclk;
    wire soft_req_pulse = reg_wr_en && (reg_wr_addr == ADDR_CTRL) &&
                          reg_wr_strb[0] && reg_wr_data[1];

    // Request level: aclk -> pclk. Reset only by the domain reset, not by soft reset.
    cdc_sync #(.WIDTH(1), .STAGES(2)) u_sync_soft_req (
        .clk   (pclk),
        .rst_n (presetn),
        .d     (soft_req_lvl),
        .q     (soft_req_sync)
    );

    // Acknowledge level: pclk -> aclk.
    cdc_sync #(.WIDTH(1), .STAGES(2)) u_sync_soft_ack (
        .clk   (aclk),
        .rst_n (aresetn),
        .d     (soft_ack_lvl),
        .q     (soft_ack_sync)
    );

    // Busy stays high until the acknowledge has returned low. Sync it into
    // pclk so the peripheral cannot move FIFO data while the aclk side is
    // still held in reset after the pclk side has been released.
    cdc_sync #(.WIDTH(1), .STAGES(2)) u_sync_soft_busy (
        .clk   (pclk),
        .rst_n (presetn),
        .d     (soft_busy),
        .q     (soft_busy_pclk)
    );

    // Hold the pclk FIFO reset while the request is present, and until the
    // local acknowledge has dropped after the request is released.
    assign pclk_soft_rst = soft_req_sync | soft_ack_lvl;

    // A reset in either clock domain resets both sides of both FIFOs. Resetting
    // only one side would leave the pointers out of step, and old words would
    // show up again. The combined reset asserts asynchronously and each domain
    // releases it through its own reset synchronizer.
    wire fifo_domain_arst_n = aresetn & presetn;

    // Synchronized resets for both clock domains (async-assert, sync-deassert)
    wire fifo_aclk_arst_n = fifo_domain_arst_n & ~soft_busy;
    wire fifo_pclk_arst_n = fifo_domain_arst_n & ~pclk_soft_rst;
    wire fifo_aclk_rst_n;
    wire fifo_pclk_rst_n;

    // fifo_aclk_rst_n is released two aclk cycles after soft_busy drops (reset
    // synchronizer), so keep blocking until the aclk FIFO side is really out of reset.
    wire soft_rst_active = soft_busy | ~fifo_aclk_rst_n;

    rst_sync #(.STAGES(2)) u_rst_sync_aclk (
        .clk    (aclk),
        .arst_n (fifo_aclk_arst_n),
        .srst_n (fifo_aclk_rst_n)
    );

    rst_sync #(.STAGES(2)) u_rst_sync_pclk (
        .clk    (pclk),
        .arst_n (fifo_pclk_arst_n),
        .srst_n (fifo_pclk_rst_n)
    );

    // Synchronize CTRL.ENABLE into pclk domain
    wire enable_pclk;

    cdc_sync #(.WIDTH(1), .STAGES(2)) u_sync_enable (
        .clk   (pclk),
        .rst_n (fifo_pclk_rst_n),
        .d     (ctrl_enable),
        .q     (enable_pclk)
    );

    // -------------------------------------------------------------------------
    // TX Async FIFO (aclk -> pclk) and RX Async FIFO (pclk -> aclk)
    // -------------------------------------------------------------------------
    wire                     tx_winc;
    wire                     tx_wfull;
    wire [FIFO_ADDR_WIDTH:0] tx_wlevel;
    wire                     tx_rempty;
    wire                     tx_rinc;

    wire                     rx_winc;
    wire                     rx_wfull;
    wire                     rx_rinc;
    wire [DATA_WIDTH-1:0]    rx_rdata;
    wire                     rx_rempty;
    wire [FIFO_ADDR_WIDTH:0] rx_rlevel;

    /* verilator lint_off UNUSEDSIGNAL */
    wire [FIFO_ADDR_WIDTH:0] tx_rlevel_unused;
    wire [FIFO_ADDR_WIDTH:0] rx_wlevel_unused;
    /* verilator lint_on UNUSEDSIGNAL */

    // TX_DATA is a word-wide FIFO port, so a write with any WSTRB bit clear
    // is rejected with SLVERR before it can push a word.
    wire tx_partial_write = (reg_wr_addr == ADDR_TX_DATA) &&
                            (reg_wr_strb != {(DATA_WIDTH/8){1'b1}});
    assign tx_winc = reg_wr_en && (reg_wr_addr == ADDR_TX_DATA) &&
                     (reg_wr_strb == {(DATA_WIDTH/8){1'b1}}) &&
                     !tx_wfull && !soft_rst_active;
    assign rx_rinc = reg_rd_en && (reg_rd_addr == ADDR_RX_DATA) && !rx_rempty && !soft_rst_active;

    // Once a word is offered on tx_valid, keep it there until the peripheral
    // accepts it, even if ENABLE is cleared in the meantime. ENABLE only stops
    // the next word from being offered. A reset or soft reset clears the hold.
    reg tx_pending;

    always @(posedge pclk or negedge fifo_pclk_rst_n) begin
        if (!fifo_pclk_rst_n)
            tx_pending <= 1'b0;
        else if (soft_busy_pclk)
            tx_pending <= 1'b0;
        else if (tx_valid && tx_ready)
            tx_pending <= 1'b0;
        else if (tx_valid)
            tx_pending <= 1'b1;
    end

    assign tx_valid = !tx_rempty && !soft_busy_pclk && (enable_pclk || tx_pending);
    assign tx_rinc  = tx_valid && tx_ready;

    assign rx_ready = enable_pclk && !rx_wfull && !soft_busy_pclk;
    assign rx_winc  = rx_valid && rx_ready;

    async_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (FIFO_ADDR_WIDTH)
    ) u_tx_fifo (
        .wclk   (aclk),
        .wrst_n (fifo_aclk_rst_n),
        .winc   (tx_winc),
        .wdata  (reg_wr_data),
        .wfull  (tx_wfull),
        .wlevel (tx_wlevel),
        .rclk   (pclk),
        .rrst_n (fifo_pclk_rst_n),
        .rinc   (tx_rinc),
        .rdata  (tx_data),
        .rempty (tx_rempty),
        .rlevel (tx_rlevel_unused)
    );

    async_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (FIFO_ADDR_WIDTH)
    ) u_rx_fifo (
        .wclk   (pclk),
        .wrst_n (fifo_pclk_rst_n),
        .winc   (rx_winc),
        .wdata  (rx_data),
        .wfull  (rx_wfull),
        .wlevel (rx_wlevel_unused),
        .rclk   (aclk),
        .rrst_n (fifo_aclk_rst_n),
        .rinc   (rx_rinc),
        .rdata  (rx_rdata),
        .rempty (rx_rempty),
        .rlevel (rx_rlevel)
    );

    // Synchronized aclk-domain status views (no unsynchronized cross-domain reads)
    wire tx_empty_aclk = (tx_wlevel == {(FIFO_ADDR_WIDTH+1){1'b0}});
    wire rx_full_aclk  = (rx_rlevel == FIFO_DEPTH);

    wire [3:0] int_status = {rx_underflow, tx_overflow, tx_empty_aclk, !rx_rempty};
    assign irq = |(int_status & int_en);

    // -------------------------------------------------------------------------
    // Write error decode & CSR sequential updates
    // -------------------------------------------------------------------------
    always @(*) begin
        reg_wr_err = 1'b0;
        case (reg_wr_addr)
            ADDR_CTRL,
            ADDR_STATUS,
            ADDR_INT_EN,
            ADDR_SCRATCH: reg_wr_err = 1'b0;
            ADDR_TX_DATA: reg_wr_err = tx_partial_write || tx_wfull || soft_rst_active;
            default:      reg_wr_err = 1'b1;
        endcase
    end

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            ctrl_enable  <= 1'b1;
            soft_req_lvl <= 1'b0;
            soft_busy    <= 1'b0;
            soft_pending <= 1'b0;
            int_en       <= 4'b0000;
            tx_overflow  <= 1'b0;
            rx_underflow <= 1'b0;
            scratch_reg  <= 32'h0000_0000;
        end else begin
            // Four-phase level handshake.
            // 1. aclk raises the request and holds the aclk FIFO reset.
            // 2. pclk sees the request, resets its FIFO side, and raises ack.
            // 3. aclk sees ack and drops the request, but keeps its reset.
            // 4. pclk sees the request drop, releases its reset, and drops ack.
            // 5. aclk sees ack low and only then releases its own reset.
            if (!soft_busy) begin
                if (soft_req_pulse) begin
                    soft_req_lvl <= 1'b1;
                    soft_busy    <= 1'b1;
                end
            end else if (soft_req_lvl) begin
                if (soft_ack_sync)
                    soft_req_lvl <= 1'b0;
                if (soft_req_pulse)
                    soft_pending <= 1'b1;
            end else if (!soft_ack_sync) begin
                if (soft_pending || soft_req_pulse) begin
                    soft_req_lvl <= 1'b1;
                    soft_busy    <= 1'b1;
                    soft_pending <= 1'b0;
                end else begin
                    soft_busy <= 1'b0;
                end
            end else if (soft_req_pulse) begin
                soft_pending <= 1'b1;
            end

            // Sticky RX underflow on read from empty RX FIFO
            if (reg_rd_en && (reg_rd_addr == ADDR_RX_DATA) && (rx_rempty || soft_rst_active))
                rx_underflow <= 1'b1;

            if (reg_wr_en) begin
                case (reg_wr_addr)
                    ADDR_CTRL: begin
                        if (reg_wr_strb[0]) begin
                            ctrl_enable <= reg_wr_data[0];
                            if (reg_wr_data[1]) begin
                                tx_overflow  <= 1'b0;
                                rx_underflow <= 1'b0;
                            end
                        end
                    end

                    ADDR_STATUS: begin
                        // Write-1-to-clear sticky error flags
                        if (reg_wr_strb[0]) begin
                            if (reg_wr_data[4]) tx_overflow  <= 1'b0;
                            if (reg_wr_data[5]) rx_underflow <= 1'b0;
                        end
                    end

                    ADDR_INT_EN: begin
                        if (reg_wr_strb[0])
                            int_en <= reg_wr_data[3:0];
                    end

                    ADDR_TX_DATA: begin
                        // A rejected partial write leaves the overflow flag alone.
                        // A write rejected because the FIFO is held in reset is not
                        // an overflow either: the FIFO is not full.
                        if (!tx_partial_write && tx_wfull && !soft_rst_active)
                            tx_overflow <= 1'b1;
                    end

                    ADDR_SCRATCH: begin
                        if (reg_wr_strb[0]) scratch_reg[7:0]   <= reg_wr_data[7:0];
                        if (reg_wr_strb[1]) scratch_reg[15:8]  <= reg_wr_data[15:8];
                        if (reg_wr_strb[2]) scratch_reg[23:16] <= reg_wr_data[23:16];
                        if (reg_wr_strb[3]) scratch_reg[31:24] <= reg_wr_data[31:24];
                    end

                    default: begin
                        // Read-only or unmapped address: SLVERR handled by reg_wr_err
                    end
                endcase
            end
        end
    end

    // -------------------------------------------------------------------------
    // Read mux & error decode
    // -------------------------------------------------------------------------
    always @(*) begin
        reg_rd_data = 32'h0000_0000;
        reg_rd_err  = 1'b0;

        case (reg_rd_addr)
            ADDR_CTRL: begin
                reg_rd_data = {30'd0, soft_rst_active, ctrl_enable};
            end

            ADDR_STATUS: begin
                reg_rd_data = {26'd0, rx_underflow, tx_overflow,
                               rx_rempty, rx_full_aclk, tx_empty_aclk, tx_wfull};
            end

            ADDR_FIFO_LEVEL: begin
                reg_rd_data = {
                    {(16 - (FIFO_ADDR_WIDTH + 1)){1'b0}}, rx_rlevel,
                    {(16 - (FIFO_ADDR_WIDTH + 1)){1'b0}}, tx_wlevel
                };
            end

            ADDR_INT_EN: begin
                reg_rd_data = {28'd0, int_en};
            end

            ADDR_INT_STATUS: begin
                reg_rd_data = {28'd0, int_status};
            end

            ADDR_RX_DATA: begin
                if (rx_rempty || soft_rst_active) begin
                    reg_rd_data = 32'h0000_0000;
                    reg_rd_err  = 1'b1;
                end else begin
                    reg_rd_data = rx_rdata;
                end
            end

            ADDR_SCRATCH: begin
                reg_rd_data = scratch_reg;
            end

            ADDR_VERSION: begin
                reg_rd_data = IP_VERSION;
            end

            default: begin
                reg_rd_data = 32'h0000_0000;
                reg_rd_err  = 1'b1;
            end
        endcase
    end

    // pclk side of the soft-reset handshake.
    // While the synchronized request is high, keep the pclk FIFO reset
    // asserted and raise the acknowledge after two pclk cycles so the
    // reset synchronizer has time to clear the pointers. When the request
    // drops, release the acknowledge; the reset stays asserted until then.
    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            soft_ack_lvl   <= 1'b0;
            soft_pclk_hold <= 2'd0;
        end else if (soft_req_sync) begin
            if (!soft_ack_lvl) begin
                if (soft_pclk_hold == 2'd2)
                    soft_ack_lvl <= 1'b1;
                else
                    soft_pclk_hold <= soft_pclk_hold + 2'd1;
            end
        end else begin
            soft_ack_lvl   <= 1'b0;
            soft_pclk_hold <= 2'd0;
        end
    end

endmodule
