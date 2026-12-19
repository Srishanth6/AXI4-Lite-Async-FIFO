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
    reg [1:0]  soft_rst_cnt;
    reg [3:0]  int_en;
    reg        tx_overflow;
    reg        rx_underflow;
    reg [31:0] scratch_reg;

    wire soft_rst_active = (soft_rst_cnt != 2'd0);

    // Synchronized resets for both clock domains (async-assert, sync-deassert)
    wire fifo_aclk_arst_n = aresetn & ~soft_rst_active;
    wire fifo_pclk_arst_n = presetn & ~soft_rst_active;
    wire fifo_aclk_rst_n;
    wire fifo_pclk_rst_n;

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

    assign tx_winc = reg_wr_en && (reg_wr_addr == ADDR_TX_DATA) && !tx_wfull && !soft_rst_active;
    assign rx_rinc = reg_rd_en && (reg_rd_addr == ADDR_RX_DATA) && !rx_rempty && !soft_rst_active;

    assign tx_valid = enable_pclk && !tx_rempty;
    assign tx_rinc  = tx_valid && tx_ready;

    assign rx_ready = enable_pclk && !rx_wfull;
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
            ADDR_TX_DATA: reg_wr_err = tx_wfull || soft_rst_active;
            default:      reg_wr_err = 1'b1;
        endcase
    end

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            ctrl_enable  <= 1'b1;
            soft_rst_cnt <= 2'd0;
            int_en       <= 4'b0000;
            tx_overflow  <= 1'b0;
            rx_underflow <= 1'b0;
            scratch_reg  <= 32'h0000_0000;
        end else begin
            // Decrement soft-reset pulse counter
            if (soft_rst_cnt != 2'd0)
                soft_rst_cnt <= soft_rst_cnt - 2'd1;

            // Sticky RX underflow on read from empty RX FIFO
            if (reg_rd_en && (reg_rd_addr == ADDR_RX_DATA) && (rx_rempty || soft_rst_active))
                rx_underflow <= 1'b1;

            if (reg_wr_en) begin
                case (reg_wr_addr)
                    ADDR_CTRL: begin
                        if (reg_wr_strb[0]) begin
                            ctrl_enable <= reg_wr_data[0];
                            if (reg_wr_data[1]) begin
                                soft_rst_cnt <= 2'd3;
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
                        if (tx_wfull || soft_rst_active)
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

endmodule
