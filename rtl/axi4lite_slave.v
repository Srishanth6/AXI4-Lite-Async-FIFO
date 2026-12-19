// axi4lite_slave.v
// 32-bit AXI4-Lite slave interface bridging to a simple single-cycle CSR bus.
// Supports independent AW and W arrival order (AW-first, W-first, simultaneous),
// backpressure on B and R channels, WSTRB pass-through, and OKAY/SLVERR responses.

`timescale 1ns / 1ps

module axi4lite_slave #(
    parameter ADDR_WIDTH = 8,
    parameter DATA_WIDTH = 32
) (
    input  wire                      aclk,
    input  wire                      aresetn,

    // AXI4-Lite Write Address channel
    input  wire [ADDR_WIDTH-1:0]     s_axi_awaddr,
    input  wire                      s_axi_awvalid,
    output wire                      s_axi_awready,

    // AXI4-Lite Write Data channel
    input  wire [DATA_WIDTH-1:0]     s_axi_wdata,
    input  wire [(DATA_WIDTH/8)-1:0] s_axi_wstrb,
    input  wire                      s_axi_wvalid,
    output wire                      s_axi_wready,

    // AXI4-Lite Write Response channel
    output wire [1:0]                s_axi_bresp,
    output wire                      s_axi_bvalid,
    input  wire                      s_axi_bready,

    // AXI4-Lite Read Address channel
    input  wire [ADDR_WIDTH-1:0]     s_axi_araddr,
    input  wire                      s_axi_arvalid,
    output wire                      s_axi_arready,

    // AXI4-Lite Read Data channel
    output wire [DATA_WIDTH-1:0]     s_axi_rdata,
    output wire [1:0]                s_axi_rresp,
    output wire                      s_axi_rvalid,
    input  wire                      s_axi_rready,

    // Internal CSR register interface (aclk domain)
    output wire                      reg_wr_en,
    output wire [ADDR_WIDTH-1:0]     reg_wr_addr,
    output wire [DATA_WIDTH-1:0]     reg_wr_data,
    output wire [(DATA_WIDTH/8)-1:0] reg_wr_strb,
    input  wire                      reg_wr_err,

    output wire                      reg_rd_en,
    output wire [ADDR_WIDTH-1:0]     reg_rd_addr,
    input  wire [DATA_WIDTH-1:0]     reg_rd_data,
    input  wire                      reg_rd_err
);
    localparam [1:0] RESP_OKAY   = 2'b00;
    localparam [1:0] RESP_SLVERR = 2'b10;

    // -------------------------------------------------------------------------
    // Write path state
    // -------------------------------------------------------------------------
    reg                      aw_captured;
    reg [ADDR_WIDTH-1:0]     awaddr_q;

    reg                      w_captured;
    reg [DATA_WIDTH-1:0]     wdata_q;
    reg [(DATA_WIDTH/8)-1:0] wstrb_q;

    reg                      bvalid_q;
    reg [1:0]                bresp_q;

    // Ready signals depend only on local FFs (no combinational path from VALID/BREADY)
    assign s_axi_awready = !aw_captured && !bvalid_q;
    assign s_axi_wready  = !w_captured  && !bvalid_q;

    wire aw_fire   = s_axi_awvalid && s_axi_awready;
    wire w_fire    = s_axi_wvalid  && s_axi_wready;
    wire wr_commit = (aw_captured || aw_fire) && (w_captured || w_fire);

    assign reg_wr_en   = wr_commit;
    assign reg_wr_addr = aw_captured ? awaddr_q : s_axi_awaddr;
    assign reg_wr_data = w_captured  ? wdata_q  : s_axi_wdata;
    assign reg_wr_strb = w_captured  ? wstrb_q  : s_axi_wstrb;

    assign s_axi_bvalid = bvalid_q;
    assign s_axi_bresp  = bresp_q;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            aw_captured <= 1'b0;
            awaddr_q    <= {ADDR_WIDTH{1'b0}};
            w_captured  <= 1'b0;
            wdata_q     <= {DATA_WIDTH{1'b0}};
            wstrb_q     <= {(DATA_WIDTH/8){1'b0}};
            bvalid_q    <= 1'b0;
            bresp_q     <= RESP_OKAY;
        end else begin
            // Clear write response once master accepts it
            if (bvalid_q && s_axi_bready)
                bvalid_q <= 1'b0;

            if (wr_commit) begin
                // Both AW and W are now present; commit write and issue response
                aw_captured <= 1'b0;
                w_captured  <= 1'b0;
                bvalid_q    <= 1'b1;
                bresp_q     <= reg_wr_err ? RESP_SLVERR : RESP_OKAY;
            end else begin
                // Latch whichever write channel arrived first
                if (aw_fire) begin
                    aw_captured <= 1'b1;
                    awaddr_q    <= s_axi_awaddr;
                end
                if (w_fire) begin
                    w_captured <= 1'b1;
                    wdata_q    <= s_axi_wdata;
                    wstrb_q    <= s_axi_wstrb;
                end
            end
        end
    end

    // -------------------------------------------------------------------------
    // Read path state
    // -------------------------------------------------------------------------
    reg                  rvalid_q;
    reg [DATA_WIDTH-1:0] rdata_q;
    reg [1:0]            rresp_q;

    assign s_axi_arready = !rvalid_q;

    wire ar_fire = s_axi_arvalid && s_axi_arready;

    assign reg_rd_en   = ar_fire;
    assign reg_rd_addr = s_axi_araddr;

    assign s_axi_rvalid = rvalid_q;
    assign s_axi_rdata  = rdata_q;
    assign s_axi_rresp  = rresp_q;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            rvalid_q <= 1'b0;
            rdata_q  <= {DATA_WIDTH{1'b0}};
            rresp_q  <= RESP_OKAY;
        end else begin
            if (ar_fire) begin
                rvalid_q <= 1'b1;
                rdata_q  <= reg_rd_data;
                rresp_q  <= reg_rd_err ? RESP_SLVERR : RESP_OKAY;
            end else if (rvalid_q && s_axi_rready) begin
                rvalid_q <= 1'b0;
            end
        end
    end

endmodule
