// async_fifo.v
// Parameterized dual-clock asynchronous FIFO using Gray-coded pointers.
// Uses first-word fall-through combinational read on rdata so it hooks up
// cleanly to valid/ready stream interfaces.

`timescale 1ns / 1ps

module async_fifo #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4
) (
    // Write clock domain
    input  wire                  wclk,
    input  wire                  wrst_n,
    input  wire                  winc,
    input  wire [DATA_WIDTH-1:0] wdata,
    output reg                   wfull,
    output wire [ADDR_WIDTH:0]   wlevel,

    // Read clock domain
    input  wire                  rclk,
    input  wire                  rrst_n,
    input  wire                  rinc,
    output wire [DATA_WIDTH-1:0] rdata,
    output reg                   rempty,
    output wire [ADDR_WIDTH:0]   rlevel
);
    localparam DEPTH = (1 << ADDR_WIDTH);

    // Dual-port storage array
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Write-side pointers (binary and Gray)
    reg  [ADDR_WIDTH:0]   wbin;
    reg  [ADDR_WIDTH:0]   wgray;
    wire [ADDR_WIDTH:0]   wbin_next;
    wire [ADDR_WIDTH:0]   wgray_next;
    wire [ADDR_WIDTH-1:0] waddr;
    wire                  w_en;
    wire                  wfull_next;

    // Read-side pointers (binary and Gray)
    reg  [ADDR_WIDTH:0]   rbin;
    reg  [ADDR_WIDTH:0]   rgray;
    wire [ADDR_WIDTH:0]   rbin_next;
    wire [ADDR_WIDTH:0]   rgray_next;
    wire [ADDR_WIDTH-1:0] raddr;
    wire                  r_en;
    wire                  rempty_next;

    // Synchronized pointers across clock domains
    wire [ADDR_WIDTH:0] wq2_rgray;
    wire [ADDR_WIDTH:0] rq2_wgray;
    wire [ADDR_WIDTH:0] wq2_rbin;
    wire [ADDR_WIDTH:0] rq2_wbin;

    // Helper function: Gray to binary conversion for fill-level counters
    function [ADDR_WIDTH:0] gray2bin;
        input [ADDR_WIDTH:0] g;
        integer idx;
        begin
            gray2bin[ADDR_WIDTH] = g[ADDR_WIDTH];
            for (idx = ADDR_WIDTH - 1; idx >= 0; idx = idx - 1)
                gray2bin[idx] = gray2bin[idx + 1] ^ g[idx];
        end
    endfunction

    // -------------------------------------------------------------------------
    // Memory array access
    // -------------------------------------------------------------------------
    assign waddr = wbin[ADDR_WIDTH-1:0];
    assign raddr = rbin[ADDR_WIDTH-1:0];
    assign w_en  = winc && !wfull;
    assign r_en  = rinc && !rempty;

    always @(posedge wclk) begin
        if (w_en)
            mem[waddr] <= wdata;
    end

    assign rdata = mem[raddr];

    // -------------------------------------------------------------------------
    // Pointer synchronizers (2-FF each direction)
    // -------------------------------------------------------------------------
    cdc_sync #(
        .WIDTH  (ADDR_WIDTH + 1),
        .STAGES (2)
    ) u_sync_r2w (
        .clk   (wclk),
        .rst_n (wrst_n),
        .d     (rgray),
        .q     (wq2_rgray)
    );

    cdc_sync #(
        .WIDTH  (ADDR_WIDTH + 1),
        .STAGES (2)
    ) u_sync_w2r (
        .clk   (rclk),
        .rst_n (rrst_n),
        .d     (wgray),
        .q     (rq2_wgray)
    );

    // -------------------------------------------------------------------------
    // Write domain pointer & full logic
    // -------------------------------------------------------------------------
    assign wbin_next  = wbin + {{ADDR_WIDTH{1'b0}}, w_en};
    assign wgray_next = (wbin_next >> 1) ^ wbin_next;

    // Full when upper two Gray bits are inverted and lower bits match
    assign wfull_next = (wgray_next == {~wq2_rgray[ADDR_WIDTH:ADDR_WIDTH-1],
                                         wq2_rgray[ADDR_WIDTH-2:0]});

    always @(posedge wclk or negedge wrst_n) begin
        if (!wrst_n) begin
            wbin  <= {(ADDR_WIDTH+1){1'b0}};
            wgray <= {(ADDR_WIDTH+1){1'b0}};
            wfull <= 1'b0;
        end else begin
            wbin  <= wbin_next;
            wgray <= wgray_next;
            wfull <= wfull_next;
        end
    end

    assign wq2_rbin = gray2bin(wq2_rgray);
    assign wlevel   = wbin - wq2_rbin;

    // -------------------------------------------------------------------------
    // Read domain pointer & empty logic
    // -------------------------------------------------------------------------
    assign rbin_next   = rbin + {{ADDR_WIDTH{1'b0}}, r_en};
    assign rgray_next  = (rbin_next >> 1) ^ rbin_next;
    assign rempty_next = (rgray_next == rq2_wgray);

    always @(posedge rclk or negedge rrst_n) begin
        if (!rrst_n) begin
            rbin   <= {(ADDR_WIDTH+1){1'b0}};
            rgray  <= {(ADDR_WIDTH+1){1'b0}};
            rempty <= 1'b1;
        end else begin
            rbin   <= rbin_next;
            rgray  <= rgray_next;
            rempty <= rempty_next;
        end
    end

    assign rq2_wbin = gray2bin(rq2_wgray);
    assign rlevel   = rq2_wbin - rbin;

endmodule
