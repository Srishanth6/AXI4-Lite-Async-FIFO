// Verification-only code. These lint messages are expected for testbench
// counters, queues, and clock generators, and are not RTL issues.
/* verilator lint_off BLKSEQ */
/* verilator lint_off PROCASSINIT */
/* verilator lint_off MULTIDRIVENPROC */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off SYNCASYNCNET */
/* verilator lint_off ZERODLY */
// axi4lite_sva_checker.sv
// SystemVerilog assertion checker for the AXI4-Lite slave port and the two
// async FIFOs. Instantiated from the testbench (no RTL changes).
//
// Checks:
//   - VALID and payload stay stable while VALID is high and READY is low
//     (AW, W, B, AR, R channels)
//   - BVALID and RVALID are low while aresetn is low
//   - BRESP / RRESP are only OKAY (2'b00) or SLVERR (2'b10)
//   - no AXI write into a full FIFO and no read out of an empty FIFO
//   - VALID / READY / IRQ outputs are never X out of reset
//
// Each property also has a hit counter, incremented whenever the check is
// actually exercised, so the testbench can show the assertions were live.

`timescale 1ns / 1ps

module axi4lite_sva_checker (
    input logic        aclk,
    input logic        aresetn,
    input logic        pclk,
    input logic        presetn,

    input logic [7:0]  s_axi_awaddr,
    input logic        s_axi_awvalid,
    input logic        s_axi_awready,

    input logic [31:0] s_axi_wdata,
    input logic [3:0]  s_axi_wstrb,
    input logic        s_axi_wvalid,
    input logic        s_axi_wready,

    input logic [1:0]  s_axi_bresp,
    input logic        s_axi_bvalid,
    input logic        s_axi_bready,

    input logic [7:0]  s_axi_araddr,
    input logic        s_axi_arvalid,
    input logic        s_axi_arready,

    input logic [31:0] s_axi_rdata,
    input logic [1:0]  s_axi_rresp,
    input logic        s_axi_rvalid,
    input logic        s_axi_rready,

    input logic        irq,

    // FIFO internals (aclk is the TX write clock and the RX read clock,
    // pclk is the TX read clock and the RX write clock)
    input logic        tx_wfull,
    input logic        tx_w_en,
    input logic        tx_fifo_wrst_n,
    input logic        tx_rempty,
    input logic        tx_r_en,
    input logic        tx_fifo_rrst_n,

    input logic        rx_wfull,
    input logic        rx_w_en,
    input logic        rx_fifo_wrst_n,
    input logic        rx_rempty,
    input logic        rx_r_en,
    input logic        rx_fifo_rrst_n
);

    localparam logic [1:0] RESP_OKAY   = 2'b00;
    localparam logic [1:0] RESP_SLVERR = 2'b10;

    // Set by the testbench around an intentional protocol violation so the
    // master-side stability checks can be shown to fire. Left at 0 in normal runs.
    logic expect_master_violation = 1'b0;

    int hit_aw_stall    = 0;
    int hit_w_stall     = 0;
    int hit_b_stall     = 0;
    int hit_ar_stall    = 0;
    int hit_r_stall     = 0;
    int hit_reset       = 0;
    int hit_bresp       = 0;
    int hit_rresp       = 0;
    int hit_tx_full     = 0;
    int hit_tx_empty    = 0;
    int hit_rx_full     = 0;
    int hit_rx_empty    = 0;
    int hit_known       = 0;
    int fail_count      = 0;

    // ---------------------------------------------------------------------
    // AW channel
    // ---------------------------------------------------------------------
    a_awvalid_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_awvalid && !s_axi_awready) |=> s_axi_awvalid
    ) else begin
        fail_count++;
        $error("AWVALID dropped while AWREADY was low");
    end

    a_awaddr_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_awvalid && !s_axi_awready) |=> $stable(s_axi_awaddr)
    ) else begin
        fail_count++;
        $error("AWADDR changed while AWVALID was waiting for AWREADY");
    end

    // ---------------------------------------------------------------------
    // W channel
    // ---------------------------------------------------------------------
    a_wvalid_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_wvalid && !s_axi_wready) |=> s_axi_wvalid
    ) else begin
        fail_count++;
        $error("WVALID dropped while WREADY was low");
    end

    a_wdata_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_wvalid && !s_axi_wready) |=> $stable(s_axi_wdata)
    ) else begin
        fail_count++;
        $error("WDATA changed while WVALID was waiting for WREADY");
    end

    a_wstrb_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_wvalid && !s_axi_wready) |=> $stable(s_axi_wstrb)
    ) else begin
        fail_count++;
        $error("WSTRB changed while WVALID was waiting for WREADY");
    end

    // ---------------------------------------------------------------------
    // B channel
    // ---------------------------------------------------------------------
    a_bvalid_stable: assert property (
        @(posedge aclk) disable iff (!aresetn)
        (s_axi_bvalid && !s_axi_bready) |=> s_axi_bvalid
    ) else begin
        fail_count++;
        $error("BVALID dropped before BREADY");
    end

    a_bresp_stable: assert property (
        @(posedge aclk) disable iff (!aresetn)
        (s_axi_bvalid && !s_axi_bready) |=> $stable(s_axi_bresp)
    ) else begin
        fail_count++;
        $error("BRESP changed while BVALID was waiting for BREADY");
    end

    a_bresp_legal: assert property (
        @(posedge aclk) disable iff (!aresetn)
        s_axi_bvalid |-> (s_axi_bresp == RESP_OKAY || s_axi_bresp == RESP_SLVERR)
    ) else begin
        fail_count++;
        $error("Illegal BRESP %b", s_axi_bresp);
    end

    // ---------------------------------------------------------------------
    // AR channel
    // ---------------------------------------------------------------------
    a_arvalid_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_arvalid && !s_axi_arready) |=> s_axi_arvalid
    ) else begin
        fail_count++;
        $error("ARVALID dropped while ARREADY was low");
    end

    a_araddr_stable: assert property (
        @(posedge aclk) disable iff (!aresetn || expect_master_violation)
        (s_axi_arvalid && !s_axi_arready) |=> $stable(s_axi_araddr)
    ) else begin
        fail_count++;
        $error("ARADDR changed while ARVALID was waiting for ARREADY");
    end

    // ---------------------------------------------------------------------
    // R channel
    // ---------------------------------------------------------------------
    a_rvalid_stable: assert property (
        @(posedge aclk) disable iff (!aresetn)
        (s_axi_rvalid && !s_axi_rready) |=> s_axi_rvalid
    ) else begin
        fail_count++;
        $error("RVALID dropped before RREADY");
    end

    a_rdata_stable: assert property (
        @(posedge aclk) disable iff (!aresetn)
        (s_axi_rvalid && !s_axi_rready) |=> $stable(s_axi_rdata)
    ) else begin
        fail_count++;
        $error("RDATA changed while RVALID was waiting for RREADY");
    end

    a_rresp_stable: assert property (
        @(posedge aclk) disable iff (!aresetn)
        (s_axi_rvalid && !s_axi_rready) |=> $stable(s_axi_rresp)
    ) else begin
        fail_count++;
        $error("RRESP changed while RVALID was waiting for RREADY");
    end

    a_rresp_legal: assert property (
        @(posedge aclk) disable iff (!aresetn)
        s_axi_rvalid |-> (s_axi_rresp == RESP_OKAY || s_axi_rresp == RESP_SLVERR)
    ) else begin
        fail_count++;
        $error("Illegal RRESP %b", s_axi_rresp);
    end

    // ---------------------------------------------------------------------
    // Reset: slave must not present a response while aresetn is low.
    // Checked asynchronously so a reset pulse between clock edges is caught.
    // ---------------------------------------------------------------------
    always @(aresetn or s_axi_bvalid or s_axi_rvalid) begin
        if (aresetn === 1'b0) begin
            a_reset_bvalid: assert (s_axi_bvalid === 1'b0)
                else begin
                    fail_count++;
                    $error("BVALID high while aresetn is low");
                end
            a_reset_rvalid: assert (s_axi_rvalid === 1'b0)
                else begin
                    fail_count++;
                    $error("RVALID high while aresetn is low");
                end
        end
    end

    // ---------------------------------------------------------------------
    // Known values on handshake outputs after reset
    // ---------------------------------------------------------------------
    a_aclk_outputs_known: assert property (
        @(posedge aclk) disable iff (!aresetn)
        !$isunknown({s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_arready,
                     s_axi_rvalid, irq})
    ) else begin
        fail_count++;
        $error("X/Z on an AXI4-Lite or IRQ output");
    end

    // ---------------------------------------------------------------------
    // FIFO invariants
    // ---------------------------------------------------------------------
    a_tx_no_write_when_full: assert property (
        @(posedge aclk) disable iff (!tx_fifo_wrst_n)
        tx_wfull |-> !tx_w_en
    ) else begin
        fail_count++;
        $error("TX FIFO wrote while full");
    end

    a_tx_no_read_when_empty: assert property (
        @(posedge pclk) disable iff (!tx_fifo_rrst_n)
        tx_rempty |-> !tx_r_en
    ) else begin
        fail_count++;
        $error("TX FIFO read while empty");
    end

    a_rx_no_write_when_full: assert property (
        @(posedge pclk) disable iff (!rx_fifo_wrst_n)
        rx_wfull |-> !rx_w_en
    ) else begin
        fail_count++;
        $error("RX FIFO wrote while full");
    end

    a_rx_no_read_when_empty: assert property (
        @(posedge aclk) disable iff (!rx_fifo_rrst_n)
        rx_rempty |-> !rx_r_en
    ) else begin
        fail_count++;
        $error("RX FIFO read while empty");
    end

    // ---------------------------------------------------------------------
    // Hit counters
    // ---------------------------------------------------------------------
    always @(posedge aclk) begin
        if (aresetn) begin
            if (s_axi_awvalid && !s_axi_awready) hit_aw_stall++;
            if (s_axi_wvalid  && !s_axi_wready)  hit_w_stall++;
            if (s_axi_bvalid  && !s_axi_bready)  hit_b_stall++;
            if (s_axi_arvalid && !s_axi_arready) hit_ar_stall++;
            if (s_axi_rvalid  && !s_axi_rready)  hit_r_stall++;
            if (s_axi_bvalid) hit_bresp++;
            if (s_axi_rvalid) hit_rresp++;
            if (rx_fifo_rrst_n && rx_rempty) hit_rx_empty++;
            hit_known++;
        end
        if (tx_fifo_wrst_n && tx_wfull) hit_tx_full++;
    end

    always @(posedge pclk) begin
        if (tx_fifo_rrst_n && tx_rempty) hit_tx_empty++;
        if (rx_fifo_wrst_n && rx_wfull)  hit_rx_full++;
    end

    always @(negedge aresetn) begin
        hit_reset++;
    end

endmodule
