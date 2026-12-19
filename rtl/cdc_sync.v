// cdc_sync.v
// Basic CDC building blocks:
//   1. cdc_sync : multi-stage (default 2-FF) synchronizer for single-bit or Gray-coded buses
//   2. rst_sync : async-assert, sync-deassert active-low reset synchronizer

`timescale 1ns / 1ps

module cdc_sync #(
    parameter WIDTH  = 1,
    parameter STAGES = 2
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire [WIDTH-1:0] d,
    output wire [WIDTH-1:0] q
);
    reg [WIDTH-1:0] sync_pipe [0:STAGES-1];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < STAGES; i = i + 1)
                sync_pipe[i] <= {WIDTH{1'b0}};
        end else begin
            sync_pipe[0] <= d;
            for (i = 1; i < STAGES; i = i + 1)
                sync_pipe[i] <= sync_pipe[i-1];
        end
    end

    assign q = sync_pipe[STAGES-1];

endmodule

/* verilator lint_off DECLFILENAME */
module rst_sync #(
    parameter STAGES = 2
) (
    input  wire clk,
    input  wire arst_n,
    output wire srst_n
);
    reg [STAGES-1:0] rst_pipe;

    always @(posedge clk or negedge arst_n) begin
        if (!arst_n)
            rst_pipe <= {STAGES{1'b0}};
        else
            rst_pipe <= {rst_pipe[STAGES-2:0], 1'b1};
    end

    assign srst_n = rst_pipe[STAGES-1];

endmodule
/* verilator lint_on DECLFILENAME */
