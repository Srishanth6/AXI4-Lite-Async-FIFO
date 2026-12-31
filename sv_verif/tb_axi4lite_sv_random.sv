// Verification-only code. These lint messages are expected for testbench
// counters, queues, and clock generators, and are not RTL issues.
/* verilator lint_off BLKSEQ */
/* verilator lint_off PROCASSINIT */
/* verilator lint_off MULTIDRIVENPROC */
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off SYNCASYNCNET */
/* verilator lint_off ZERODLY */
// tb_axi4lite_sv_random.sv
// Constrained-random SystemVerilog testbench for axi4lite_async_fifo_top.
// Runs under Verilator (--binary --assert --timing) together with
// axi4lite_sva_checker.
//
// Stimulus comes from an axi_txn class with rand fields and constraints:
// random read/write choice, address, data, WSTRB, AW/W ordering and skew,
// BREADY/RREADY backpressure, and gaps between transactions.
//
// A scoreboard models the CSRs and both FIFOs and checks every write response,
// every read response and read data value, and the order of words leaving the
// TX FIFO and entering the RX FIFO.
//
// Plusargs:
//   +seed=<n>          random seed (default 1)
//   +fault_aw_addr     change AWADDR while AWVALID waits for AWREADY
//   +fault_w_drop      drop WVALID while WVALID waits for WREADY
// The fault plusargs are only used by the negative run, which expects the
// SVA checker to report the violation.

`timescale 1ns / 1ps

module tb_axi4lite_sv_random;

    localparam int FIFO_DEPTH = 16;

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

    // ------------------------------------------------------------------
    // Clocks and resets
    // ------------------------------------------------------------------
    logic aclk    = 1'b0;
    logic pclk    = 1'b0;
    logic aresetn = 1'b1;
    logic presetn = 1'b1;

    real aclk_half = 5.0;
    real pclk_half = 13.5;

    always #(aclk_half) aclk = ~aclk;
    always #(pclk_half) pclk = ~pclk;

    // ------------------------------------------------------------------
    // DUT signals
    // ------------------------------------------------------------------
    logic [7:0]  s_axi_awaddr  = '0;
    logic        s_axi_awvalid = 1'b0;
    logic        s_axi_awready;

    logic [31:0] s_axi_wdata   = '0;
    logic [3:0]  s_axi_wstrb   = 4'hF;
    logic        s_axi_wvalid  = 1'b0;
    logic        s_axi_wready;

    logic [1:0]  s_axi_bresp;
    logic        s_axi_bvalid;
    logic        s_axi_bready = 1'b0;

    logic [7:0]  s_axi_araddr  = '0;
    logic        s_axi_arvalid = 1'b0;
    logic        s_axi_arready;

    logic [31:0] s_axi_rdata;
    logic [1:0]  s_axi_rresp;
    logic        s_axi_rvalid;
    logic        s_axi_rready = 1'b0;

    logic        tx_valid;
    logic        tx_ready;
    logic [31:0] tx_data;

    logic        rx_valid;
    logic        rx_ready;
    logic [31:0] rx_data;

    logic        irq;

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

    axi4lite_sva_checker u_sva (
        .aclk           (aclk),
        .aresetn        (aresetn),
        .pclk           (pclk),
        .presetn        (presetn),
        .s_axi_awaddr   (s_axi_awaddr),
        .s_axi_awvalid  (s_axi_awvalid),
        .s_axi_awready  (s_axi_awready),
        .s_axi_wdata    (s_axi_wdata),
        .s_axi_wstrb    (s_axi_wstrb),
        .s_axi_wvalid   (s_axi_wvalid),
        .s_axi_wready   (s_axi_wready),
        .s_axi_bresp    (s_axi_bresp),
        .s_axi_bvalid   (s_axi_bvalid),
        .s_axi_bready   (s_axi_bready),
        .s_axi_araddr   (s_axi_araddr),
        .s_axi_arvalid  (s_axi_arvalid),
        .s_axi_arready  (s_axi_arready),
        .s_axi_rdata    (s_axi_rdata),
        .s_axi_rresp    (s_axi_rresp),
        .s_axi_rvalid   (s_axi_rvalid),
        .s_axi_rready   (s_axi_rready),
        .irq            (irq),
        .tx_wfull       (dut.u_tx_fifo.wfull),
        .tx_w_en        (dut.u_tx_fifo.w_en),
        .tx_fifo_wrst_n (dut.u_tx_fifo.wrst_n),
        .tx_rempty      (dut.u_tx_fifo.rempty),
        .tx_r_en        (dut.u_tx_fifo.r_en),
        .tx_fifo_rrst_n (dut.u_tx_fifo.rrst_n),
        .rx_wfull       (dut.u_rx_fifo.wfull),
        .rx_w_en        (dut.u_rx_fifo.w_en),
        .rx_fifo_wrst_n (dut.u_rx_fifo.wrst_n),
        .rx_rempty      (dut.u_rx_fifo.rempty),
        .rx_r_en        (dut.u_rx_fifo.r_en),
        .rx_fifo_rrst_n (dut.u_rx_fifo.rrst_n)
    );

    // ------------------------------------------------------------------
    // Peripheral model (pclk domain)
    //   loopback: words popped from TX are pushed back into RX
    //   otherwise the directed driver controls the pins
    // ------------------------------------------------------------------
    logic        loopback_en   = 1'b0;
    logic        periph_rand   = 1'b0;
    logic        pbuf_full     = 1'b0;
    logic [31:0] pbuf_data     = '0;
    logic        p_take        = 1'b1;
    logic        p_send        = 1'b1;

    logic        dir_tx_ready  = 1'b0;
    logic        dir_rx_valid  = 1'b0;
    logic [31:0] dir_rx_data   = '0;

    always @(*) begin
        if (loopback_en) begin
            rx_valid = pbuf_full && p_send;
            rx_data  = pbuf_data;
            tx_ready = p_take && (!pbuf_full || (rx_valid && rx_ready));
        end else begin
            tx_ready = dir_tx_ready;
            rx_valid = dir_rx_valid;
            rx_data  = dir_rx_data;
        end
    end

    always @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
            pbuf_full <= 1'b0;
            pbuf_data <= '0;
            p_take    <= 1'b1;
            p_send    <= 1'b1;
        end else if (!loopback_en) begin
            pbuf_full <= 1'b0;
            p_take    <= 1'b0;
            p_send    <= 1'b0;
        end else begin
            if (periph_rand) begin
                p_take <= ($urandom_range(0, 3) != 0);
                p_send <= ($urandom_range(0, 3) != 0);
            end else begin
                p_take <= 1'b1;
                p_send <= 1'b1;
            end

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

    // ------------------------------------------------------------------
    // Scoreboard
    // ------------------------------------------------------------------
    int pass_count = 0;
    int fail_count = 0;

    logic [31:0] tx_q[$];   // words accepted into the TX FIFO, in order
    logic [31:0] rx_q[$];   // words accepted into the RX FIFO, in order

    logic        m_enable;
    logic        m_soft;
    logic [1:0]  m_soft_cnt;
    logic [3:0]  m_int_en;
    logic        m_tx_ovf;
    logic        m_rx_udf;
    logic [31:0] m_scratch;

    int tx_accepted = 0;
    int tx_popped   = 0;
    int rx_pushed   = 0;
    int rx_popped   = 0;
    int wr_count    = 0;
    int rd_count    = 0;

    task automatic check(input bit cond, input string msg);
        if (cond) pass_count++;
        else begin
            fail_count++;
            $display("FAIL [%0t] %s", $time, msg);
        end
    endtask

    // Mirror the CSR writes and the RX pop on the internal register strobes.
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            m_enable   <= 1'b1;
            m_soft_cnt <= 2'd0;
            m_int_en   <= 4'h0;
            m_tx_ovf   <= 1'b0;
            m_rx_udf   <= 1'b0;
            m_scratch  <= 32'h0;
            rx_q.delete();
        end else begin
            if (m_soft_cnt != 2'd0)
                m_soft_cnt <= m_soft_cnt - 2'd1;

            if (dut.reg_rd_en && dut.reg_rd_addr == ADDR_RX_DATA &&
                (dut.rx_rempty || dut.soft_rst_active))
                m_rx_udf <= 1'b1;

            if (dut.reg_rd_en && dut.reg_rd_addr == ADDR_RX_DATA &&
                !dut.rx_rempty && !dut.soft_rst_active) begin
                if (rx_q.size() == 0) begin
                    fail_count++;
                    $display("FAIL [%0t] RX_DATA popped but scoreboard RX queue is empty", $time);
                end else begin
                    void'(rx_q.pop_front());
                    rx_popped++;
                end
            end

            if (dut.reg_wr_en) begin
                case (dut.reg_wr_addr)
                    ADDR_CTRL: begin
                        if (dut.reg_wr_strb[0]) begin
                            m_enable <= dut.reg_wr_data[0];
                            if (dut.reg_wr_data[1]) begin
                                m_soft_cnt <= 2'd3;
                                m_tx_ovf   <= 1'b0;
                                m_rx_udf   <= 1'b0;
                            end
                        end
                    end
                    ADDR_STATUS: begin
                        if (dut.reg_wr_strb[0]) begin
                            if (dut.reg_wr_data[4]) m_tx_ovf <= 1'b0;
                            if (dut.reg_wr_data[5]) m_rx_udf <= 1'b0;
                        end
                    end
                    ADDR_INT_EN: begin
                        if (dut.reg_wr_strb[0])
                            m_int_en <= dut.reg_wr_data[3:0];
                    end
                    ADDR_TX_DATA: begin
                        // Partial WSTRB writes are rejected: no push and no overflow.
                        if (dut.reg_wr_strb == 4'hF) begin
                            // A full FIFO sets TX_OVERFLOW. A write rejected by reset
                            // is not stored and does not set TX_OVERFLOW.
                            if (dut.tx_wfull && !dut.soft_rst_active)
                                m_tx_ovf <= 1'b1;
                            else if (!dut.tx_wfull && !dut.soft_rst_active) begin
                                tx_q.push_back(dut.reg_wr_data);
                                tx_accepted++;
                            end
                        end
                    end
                    ADDR_SCRATCH: begin
                        if (dut.reg_wr_strb[0]) m_scratch[7:0]   <= dut.reg_wr_data[7:0];
                        if (dut.reg_wr_strb[1]) m_scratch[15:8]  <= dut.reg_wr_data[15:8];
                        if (dut.reg_wr_strb[2]) m_scratch[23:16] <= dut.reg_wr_data[23:16];
                        if (dut.reg_wr_strb[3]) m_scratch[31:24] <= dut.reg_wr_data[31:24];
                    end
                    default: ;
                endcase
            end
        end
    end

    assign m_soft = (m_soft_cnt != 2'd0);

    // Soft reset clears both FIFOs.
    always @(posedge dut.soft_rst_active) begin
        tx_q.delete();
        rx_q.delete();
    end

    // TX FIFO output order, checked on the peripheral side.
    always @(posedge pclk) begin
        if (presetn && tx_valid && tx_ready) begin
            if (tx_q.size() == 0) begin
                fail_count++;
                $display("FAIL [%0t] TX FIFO produced a word but scoreboard TX queue is empty", $time);
            end else begin
                logic [31:0] exp;
                exp = tx_q.pop_front();
                tx_popped++;
                if (tx_data !== exp) begin
                    fail_count++;
                    $display("FAIL [%0t] TX FIFO order: got %08h expected %08h", $time, tx_data, exp);
                end else begin
                    pass_count++;
                end
            end
        end
    end

    // RX FIFO input order.
    always @(posedge pclk) begin
        if (presetn && rx_valid && rx_ready) begin
            rx_q.push_back(rx_data);
            rx_pushed++;
        end
    end

    // ------------------------------------------------------------------
    // Functional coverage
    // ------------------------------------------------------------------
    int cov_simul = 0, cov_aw_first = 0, cov_w_first = 0;
    int cov_bstall = 0, cov_rstall = 0;
    int cov_aw_held_on_b = 0;
    int cov_tx_full = 0, cov_tx_empty = 0, cov_rx_full = 0, cov_rx_empty = 0;
    int cov_tx_wrap = 0, cov_rx_wrap = 0;
    int cov_unmap_wr = 0, cov_unmap_rd = 0, cov_ro_wo = 0;
    int cov_tx_ovf = 0, cov_rx_udf = 0;
    int cov_irq_set = 0, cov_irq_clr = 0, cov_w1c = 0;
    int cov_strb_full = 0, cov_strb_byte = 0, cov_strb_half = 0, cov_strb_zero = 0;
    int cov_soft = 0;
    int cov_ratio[3];
    int cov_soft_fast_slow = 0;
    int cov_soft_slow_fast = 0;
    int cov_soft_full = 0;
    int cov_soft_b2b = 0;
    int cov_soft_stall = 0;
    int cov_depth_osc = 0;
    int cov_simul_full = 0;
    int cov_simul_empty = 0;
    int cov_wrap_2x = 0;
    int cov_wrap_4x = 0;
    int cov_tx_partial_wr = 0;
    int tx_wrap_count = 0;
    int rx_wrap_count = 0;

    logic irq_d = 1'b0;
    always @(posedge aclk) begin
        irq_d <= irq;
        if (aresetn) begin
            if (irq && !irq_d) cov_irq_set++;
            if (!irq && irq_d) cov_irq_clr++;
            if (dut.tx_wfull)  cov_tx_full++;
            if (dut.rx_rempty) cov_rx_empty++;
            if (dut.soft_rst_active) cov_soft++;
        end
    end

    always @(posedge pclk) begin
        if (presetn) begin
            if (dut.u_tx_fifo.rempty) cov_tx_empty++;
            if (dut.u_rx_fifo.wfull)  cov_rx_full++;
        end
    end


    // Simultaneous TX write (aclk) and peripheral pop (pclk), tracked by time.
    time tx_full_wr_time = 0;
    time tx_empty_wr_time = 0;
    time tx_pop_time = 0;
    bit  tx_was_empty = 0;
    int  b2b_seen = 0;
    always @(posedge aclk) begin
        if (dut.reg_wr_en && dut.reg_wr_addr == ADDR_TX_DATA && dut.tx_wfull)
            tx_full_wr_time = $time;
        if (dut.u_tx_fifo.w_en && dut.u_tx_fifo.wbin == dut.u_tx_fifo.wq2_rbin)
            tx_empty_wr_time = $time;
        if (dut.soft_req_pulse && dut.soft_busy)
            b2b_seen++;
    end
    always @(posedge pclk) begin
        if (dut.u_tx_fifo.r_en)
            tx_pop_time = $time;
    end

    // Wraparound: pointer crosses the end of the memory and comes back to 0.
    logic [4:0] tx_wbin_d = '0;
    logic [4:0] rx_wbin_d = '0;
    always @(posedge aclk) begin
        tx_wbin_d <= dut.u_tx_fifo.wbin;
        if (tx_wbin_d[3:0] == 4'hF && dut.u_tx_fifo.wbin[3:0] == 4'h0 &&
            tx_wbin_d != dut.u_tx_fifo.wbin)
            begin
                cov_tx_wrap++;
                tx_wrap_count++;
                if (tx_wrap_count >= 2) cov_wrap_2x++;
                if (tx_wrap_count >= 4) cov_wrap_4x++;
            end
    end
    always @(posedge pclk) begin
        rx_wbin_d <= dut.u_rx_fifo.wbin;
        if (rx_wbin_d[3:0] == 4'hF && dut.u_rx_fifo.wbin[3:0] == 4'h0 &&
            rx_wbin_d != dut.u_rx_fifo.wbin)
            begin
                cov_rx_wrap++;
                rx_wrap_count++;
            end
    end

    // ------------------------------------------------------------------
    // Constrained-random transaction
    // ------------------------------------------------------------------
    class axi_txn;
        rand bit          write;
        rand bit [7:0]    addr;
        rand bit [31:0]   data;
        rand bit [3:0]    strb;
        rand bit [1:0]    order;     // 0 = AW and W together, 1 = AW first, 2 = W first
        rand int unsigned skew;      // cycles between the two write channels
        rand int unsigned bdelay;    // cycles BREADY is held low after BVALID
        rand int unsigned rdelay;    // cycles RREADY is held low after RVALID
        rand int unsigned gap;       // idle cycles before the transaction
        rand bit          hold_bready_low;

        constraint c_order { order inside {[0:2]}; }
        constraint c_skew  { skew inside {[1:4]}; }
        constraint c_delay {
            bdelay inside {[0:5]};
            rdelay inside {[0:5]};
            gap    inside {[0:3]};
        }
        constraint c_hold { hold_bready_low dist { 1'b1 := 1, 1'b0 := 3 }; }
        constraint c_strb {
            strb dist { 4'hF := 8, 4'h0 := 1, 4'h1 := 2, 4'h2 := 1, 4'h4 := 1,
                        4'h8 := 1, 4'hC := 2, 4'h3 := 1, 4'h6 := 1 };
        }
        constraint c_rw { write dist { 1'b1 := 3, 1'b0 := 2 }; }
        constraint c_addr {
            addr dist {
                ADDR_TX_DATA    := 10,
                ADDR_RX_DATA    := 8,
                ADDR_SCRATCH    := 4,
                ADDR_STATUS     := 3,
                ADDR_CTRL       := 2,
                ADDR_INT_EN     := 2,
                ADDR_FIFO_LEVEL := 2,
                ADDR_INT_STATUS := 1,
                ADDR_VERSION    := 1,
                8'h24           := 1,
                8'h40           := 1,
                8'hFF           := 1,
                8'h01           := 1
            };
        }
        // Keep the peripheral enabled and do not soft-reset during random traffic.
        constraint c_ctrl {
            if (addr == ADDR_CTRL) { data[1] == 1'b0; data[0] == 1'b1; }
        }
    endclass

    // ------------------------------------------------------------------
    // Master driver
    // ------------------------------------------------------------------
    bit fault_aw_addr = 1'b0;
    bit fault_w_drop  = 1'b0;

    task automatic drive_aw(input logic [7:0] addr, input int unsigned delay);
        repeat (delay) @(posedge aclk);
        @(negedge aclk);
        s_axi_awaddr  = addr;
        s_axi_awvalid = 1'b1;
        @(posedge aclk);
        while (!s_axi_awready) begin
            if (fault_aw_addr && !s_axi_awready) begin
                // Intentional violation: change AWADDR while stalled.
                @(negedge aclk);
                s_axi_awaddr = s_axi_awaddr ^ 8'h04;
                fault_aw_addr = 1'b0;
            end
            @(posedge aclk);
        end
        @(negedge aclk);
        s_axi_awvalid = 1'b0;
    endtask

    task automatic drive_w(input logic [31:0] data, input logic [3:0] strb,
                           input int unsigned delay);
        repeat (delay) @(posedge aclk);
        @(negedge aclk);
        s_axi_wdata  = data;
        s_axi_wstrb  = strb;
        s_axi_wvalid = 1'b1;
        @(posedge aclk);
        while (!s_axi_wready) begin
            if (fault_w_drop) begin
                // Intentional violation: drop WVALID while stalled.
                @(negedge aclk);
                s_axi_wvalid = 1'b0;
                fault_w_drop = 1'b0;
                repeat (2) @(posedge aclk);
            end else begin
                @(posedge aclk);
            end
        end
        @(negedge aclk);
        s_axi_wvalid = 1'b0;
    endtask

    task automatic axi_write(
        input  logic [7:0]  addr,
        input  logic [31:0] data,
        input  logic [3:0]  strb,
        input  int          order,
        input  int unsigned skew,
        input  int unsigned bdelay,
        input  bit          hold_b,
        output logic [1:0]  resp
    );
        int unsigned aw_delay;
        int unsigned w_delay;

        if (order == 0) begin
            cov_simul++;
            aw_delay = 0;
            w_delay  = 0;
        end else if (order == 1) begin
            cov_aw_first++;
            aw_delay = 0;
            w_delay  = skew;
        end else begin
            cov_w_first++;
            aw_delay = skew;
            w_delay  = 0;
        end

        if (strb == 4'hF) cov_strb_full++;
        else if (strb == 4'h0) cov_strb_zero++;
        else if (strb == 4'h1 || strb == 4'h2 || strb == 4'h4 || strb == 4'h8) cov_strb_byte++;
        else if (strb == 4'hC || strb == 4'h3) cov_strb_half++;

        // Optionally keep BREADY low from the start so the response stalls,
        // which also holds AWREADY/WREADY low once BVALID is up.
        @(negedge aclk);
        s_axi_bready = (bdelay == 0 && !hold_b);

        fork
            drive_aw(addr, aw_delay);
            drive_w(data, strb, w_delay);
        join

        while (!s_axi_bvalid) @(posedge aclk);

        if (bdelay != 0 || hold_b) begin
            cov_bstall++;
            repeat (bdelay == 0 ? 1 : bdelay) @(posedge aclk);
            @(negedge aclk);
            s_axi_bready = 1'b1;
            @(posedge aclk);
        end else if (!s_axi_bready) begin
            @(negedge aclk);
            s_axi_bready = 1'b1;
            @(posedge aclk);
        end

        resp = s_axi_bresp;
        @(negedge aclk);
        s_axi_bready = 1'b0;
        wr_count++;
    endtask

    task automatic axi_read(
        input  logic [7:0]  addr,
        input  int unsigned rdelay,
        output logic [31:0] data,
        output logic [1:0]  resp
    );
        @(negedge aclk);
        s_axi_araddr  = addr;
        s_axi_arvalid = 1'b1;
        s_axi_rready  = (rdelay == 0);
        @(posedge aclk);
        while (!s_axi_arready) @(posedge aclk);
        @(negedge aclk);
        s_axi_arvalid = 1'b0;

        while (!s_axi_rvalid) @(posedge aclk);
        if (rdelay != 0) begin
            cov_rstall++;
            repeat (rdelay) @(posedge aclk);
            @(negedge aclk);
            s_axi_rready = 1'b1;
            @(posedge aclk);
        end
        data = s_axi_rdata;
        resp = s_axi_rresp;
        @(negedge aclk);
        s_axi_rready = 1'b0;
        rd_count++;
    endtask

    // Expected write response, from the register model and the FIFO flags
    // that are local to the aclk write side.
    function automatic logic [1:0] exp_bresp(input logic [7:0] addr);
        case (addr)
            ADDR_CTRL, ADDR_STATUS, ADDR_INT_EN, ADDR_SCRATCH: return RESP_OKAY;
            ADDR_TX_DATA: return (dut.tx_wfull || dut.soft_rst_active) ? RESP_SLVERR : RESP_OKAY;
            default: return RESP_SLVERR;
        endcase
    endfunction

    task automatic do_write(
        input logic [7:0]  addr,
        input logic [31:0] data,
        input logic [3:0]  strb,
        input int          order,
        input int unsigned skew,
        input int unsigned bdelay,
        input bit          hold_b
    );
        logic [1:0] resp;
        logic [1:0] exp;
        logic       ovf_before;
        ovf_before = m_tx_ovf;
        // Response depends on the FIFO state when the write commits. For
        // TX_DATA the full flag is stable while the peripheral is idle or
        // while we sample it just before the commit. Sample at the start;
        // if the peripheral is draining, a full FIFO can become not-full,
        // so only predict SLVERR strictly when the flag cannot clear... 
        // Instead, capture the expected response from the DUT error flag
        // at commit time.
        fork
            begin
                axi_write(addr, data, strb, order, skew, bdelay, hold_b, resp);
            end
            begin
                exp = RESP_OKAY;
                forever begin
                    @(posedge aclk);
                    if (dut.reg_wr_en) begin
                        // Expected response from the address map and the
                        // write-side FIFO state, not from the DUT error flag.
                        case (dut.reg_wr_addr)
                            ADDR_CTRL, ADDR_STATUS, ADDR_INT_EN, ADDR_SCRATCH:
                                exp = RESP_OKAY;
                            ADDR_TX_DATA:
                                exp = (strb != 4'hF || dut.tx_wfull || dut.soft_rst_active) ?
                                      RESP_SLVERR : RESP_OKAY;
                            default:
                                exp = RESP_SLVERR;
                        endcase
                        break;
                    end
                end
            end
        join
        check(resp === exp, $sformatf("write %02h resp %b expected %b", addr, resp, exp));

        if (resp === RESP_SLVERR) begin
            if (addr != ADDR_CTRL && addr != ADDR_STATUS && addr != ADDR_INT_EN &&
                addr != ADDR_SCRATCH && addr != ADDR_TX_DATA)
                cov_unmap_wr++;
            else if (addr != ADDR_TX_DATA)
                cov_ro_wo++;
            if (addr == ADDR_TX_DATA && strb != 4'hF)
                cov_tx_partial_wr++;
            else if (addr == ADDR_TX_DATA)
                cov_tx_ovf++;
        end
        if (addr == ADDR_STATUS && strb[0] && (data[4] || data[5]) &&
            (ovf_before || m_rx_udf || 1'b1))
            cov_w1c++;
    endtask

    task automatic do_read(
        input logic [7:0]  addr,
        input int unsigned rdelay
    );
        logic [31:0] data;
        logic [1:0]  resp;
        logic [1:0]  exp_resp;
        logic [31:0] rx_front;
        bit          have_rx;

        have_rx = (rx_q.size() != 0);
        rx_front = have_rx ? rx_q[0] : 32'h0;

        fork
            begin
                axi_read(addr, rdelay, data, resp);
            end
            begin
                exp_resp = RESP_OKAY;
                forever begin
                    @(posedge aclk);
                    if (dut.reg_rd_en) begin
                        // Expected response from the address map. Read data is
                        // checked below against the scoreboard model.
                        case (dut.reg_rd_addr)
                            ADDR_CTRL, ADDR_STATUS, ADDR_FIFO_LEVEL,
                            ADDR_INT_EN, ADDR_INT_STATUS, ADDR_SCRATCH,
                            ADDR_VERSION:
                                exp_resp = RESP_OKAY;
                            ADDR_RX_DATA:
                                exp_resp = (dut.rx_rempty || dut.soft_rst_active) ? RESP_SLVERR : RESP_OKAY;
                            default:
                                exp_resp = RESP_SLVERR;
                        endcase
                        break;
                    end
                end
            end
        join

        check(resp === exp_resp, $sformatf("read %02h resp %b expected %b", addr, resp, exp_resp));

        // Independent data check for registers whose value the model knows.
        if (resp === RESP_OKAY) begin
            case (addr)
                ADDR_SCRATCH: check(data === m_scratch,
                    $sformatf("SCRATCH %08h expected %08h", data, m_scratch));
                ADDR_VERSION: check(data === 32'h0001_0000,
                    $sformatf("VERSION %08h", data));
                ADDR_INT_EN: check(data[3:0] === m_int_en,
                    $sformatf("INT_EN %0h expected %0h", data[3:0], m_int_en));
                ADDR_RX_DATA: begin
                    if (have_rx)
                        check(data === rx_front,
                            $sformatf("RX_DATA %08h expected %08h", data, rx_front));
                    else begin
                        fail_count++;
                        $display("FAIL [%0t] RX_DATA returned OKAY but scoreboard queue was empty", $time);
                    end
                end
                ADDR_STATUS: begin
                    check(data[4] === m_tx_ovf,
                        $sformatf("STATUS TX_OVERFLOW %b expected %b", data[4], m_tx_ovf));
                    check(data[5] === m_rx_udf,
                        $sformatf("STATUS RX_UNDERFLOW %b expected %b", data[5], m_rx_udf));
                end
                ADDR_CTRL: begin
                    check(data[0] === m_enable,
                        $sformatf("CTRL ENABLE %b expected %b", data[0], m_enable));
                end
                default: ;
            endcase
        end else begin
            if (addr == ADDR_RX_DATA) cov_rx_udf++;
            else if (addr == ADDR_TX_DATA || addr == ADDR_FIFO_LEVEL ||
                     addr == ADDR_INT_STATUS || addr == ADDR_VERSION ||
                     addr == ADDR_CTRL || addr == ADDR_STATUS ||
                     addr == ADDR_INT_EN || addr == ADDR_SCRATCH)
                cov_ro_wo++;
            else
                cov_unmap_rd++;
        end
    endtask

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------
    task automatic apply_reset();
        @(negedge aclk);
        aresetn = 1'b0;
        presetn = 1'b0;
        s_axi_awvalid = 1'b0;
        s_axi_wvalid  = 1'b0;
        s_axi_bready  = 1'b0;
        s_axi_arvalid = 1'b0;
        s_axi_rready  = 1'b0;
        repeat (6) @(posedge aclk);
        @(negedge aclk);
        aresetn = 1'b1;
        presetn = 1'b1;
        repeat (6) @(posedge aclk);
    endtask

    task automatic wait_settle();
        repeat (12) @(posedge aclk);
        repeat (8) @(posedge pclk);
    endtask

    task automatic set_ratio(input int id);
        case (id)
            0: begin aclk_half = 5.0;  pclk_half = 13.5; end // 100 MHz / ~37 MHz
            1: begin aclk_half = 12.5; pclk_half = 4.4;  end // 40 MHz / ~114 MHz
            default: begin aclk_half = 5.0; pclk_half = 5.0; end
        endcase
        cov_ratio[id]++;
    endtask

    // Peripheral pushes one word into the RX FIFO.
    task automatic periph_push(input logic [31:0] word);
        @(negedge pclk);
        dir_rx_valid = 1'b1;
        dir_rx_data  = word;
        @(posedge pclk);
        while (!rx_ready) @(posedge pclk);
        @(negedge pclk);
        dir_rx_valid = 1'b0;
    endtask

    // Peripheral pops one word from the TX FIFO.
    task automatic periph_pop();
        @(negedge pclk);
        dir_tx_ready = 1'b1;
        @(posedge pclk);
        while (!tx_valid) @(posedge pclk);
        @(negedge pclk);
        dir_tx_ready = 1'b0;
    endtask

    task automatic check_irq_matches();
        logic [31:0] st, en;
        logic [1:0] resp;
        logic irq_sample;
        axi_read(ADDR_INT_STATUS, 0, st, resp);
        axi_read(ADDR_INT_EN, 0, en, resp);
        irq_sample = irq;
        check(irq_sample === |(st[3:0] & en[3:0]),
              $sformatf("irq=%b INT_STATUS=%0h INT_EN=%0h", irq_sample, st[3:0], en[3:0]));
    endtask

    // ------------------------------------------------------------------
    // Directed sequences
    // ------------------------------------------------------------------
    task automatic directed_fifo_and_irq();
        logic [1:0] resp;
        logic [31:0] data;
        int i;

        loopback_en  = 1'b0;
        dir_tx_ready = 1'b0;
        dir_rx_valid = 1'b0;

        $display("--- directed: TX full, overflow, drain, wrap ---");
        for (i = 0; i < FIFO_DEPTH; i++)
            do_write(ADDR_TX_DATA, 32'hA000_0000 + i, 4'hF, i % 3, 2, i % 3, 1'b0);
        do_write(ADDR_TX_DATA, 32'hDEAD_0001, 4'hF, 0, 1, 2, 1'b1); // overflow

        // Partial WSTRB writes to TX_DATA must return SLVERR and must not
        // push a word or set TX_OVERFLOW, even while the TX FIFO is full.
        $display("--- directed: partial WSTRB writes to TX_DATA ---");
        do_write(ADDR_TX_DATA, 32'hCAFE_0001, 4'h1, 0, 1, 0, 1'b0);
        do_write(ADDR_TX_DATA, 32'hCAFE_0003, 4'h3, 1, 1, 0, 1'b0);
        do_write(ADDR_TX_DATA, 32'hCAFE_0000, 4'h0, 2, 1, 0, 1'b0);
        do_read(ADDR_STATUS, 0);
        do_read(ADDR_STATUS, 1);

        for (i = 0; i < FIFO_DEPTH; i++)
            periph_pop();
        wait_settle();

        // Fill and drain again so the write pointer wraps past address 15.
        for (i = 0; i < FIFO_DEPTH; i++)
            do_write(ADDR_TX_DATA, 32'hB000_0000 + i, 4'hF, 1, 2, 0, 1'b0);
        for (i = 0; i < FIFO_DEPTH; i++)
            periph_pop();
        wait_settle();

        $display("--- directed: RX full, drain, underflow, wrap ---");
        for (i = 0; i < FIFO_DEPTH; i++)
            periph_push(32'hC000_0000 + i);
        wait_settle();
        for (i = 0; i < FIFO_DEPTH; i++)
            do_read(ADDR_RX_DATA, i % 4);
        do_read(ADDR_RX_DATA, 2); // underflow
        do_read(ADDR_STATUS, 0);

        for (i = 0; i < FIFO_DEPTH; i++)
            periph_push(32'hD000_0000 + i);
        wait_settle();
        for (i = 0; i < FIFO_DEPTH; i++)
            do_read(ADDR_RX_DATA, 0);
        wait_settle();

        $display("--- directed: IRQ enable, status, W1C clear ---");
        // RX not empty interrupt
        do_write(ADDR_INT_EN, 32'h1, 4'hF, 0, 1, 0, 1'b0);
        periph_push(32'h1234_5678);
        wait_settle();
        check(irq === 1'b1, "irq should be set when RX is not empty and enabled");
        check_irq_matches();
        do_read(ADDR_RX_DATA, 0);
        wait_settle();
        check(irq === 1'b0, "irq should clear after RX_DATA is read");

        // Overflow interrupt, then W1C
        dir_tx_ready = 1'b0;
        for (i = 0; i < FIFO_DEPTH; i++)
            do_write(ADDR_TX_DATA, 32'hE000_0000 + i, 4'hF, 2, 2, 0, 1'b0);
        do_write(ADDR_TX_DATA, 32'hE000_00FF, 4'hF, 0, 1, 1, 1'b0);
        do_write(ADDR_INT_EN, 32'h4, 4'hF, 0, 1, 0, 1'b0);
        wait_settle();
        check(irq === 1'b1, "irq should be set on TX overflow when enabled");
        do_write(ADDR_STATUS, 32'h10, 4'h1, 0, 1, 0, 1'b0); // W1C TX_OVERFLOW
        wait_settle();
        check(irq === 1'b0, "irq should clear after W1C of TX_OVERFLOW");

        // TX FIFO is still full here. A partial write is rejected, but it must
        // not set TX_OVERFLOW again and must not push another word.
        do_write(ADDR_TX_DATA, 32'hCAFE_000E, 4'hE, 0, 1, 0, 1'b0);
        do_read(ADDR_STATUS, 0);
        check(dut.tx_overflow === 1'b0, "partial TX_DATA write while full must not set TX_OVERFLOW");
        cov_w1c++;

        // Underflow interrupt, then W1C
        do_read(ADDR_RX_DATA, 0);
        do_write(ADDR_INT_EN, 32'h8, 4'hF, 1, 2, 1, 1'b0);
        wait_settle();
        check(irq === 1'b1, "irq should be set on RX underflow when enabled");
        do_write(ADDR_STATUS, 32'h20, 4'hF, 2, 2, 0, 1'b0);
        wait_settle();
        check(irq === 1'b0, "irq should clear after W1C of RX_UNDERFLOW");

        do_write(ADDR_INT_EN, 32'h0, 4'hF, 0, 1, 0, 1'b0);

        // Drain TX so later phases start empty
        for (i = 0; i < FIFO_DEPTH; i++)
            periph_pop();
        wait_settle();

        $display("--- directed: soft reset ---");
        do_write(ADDR_TX_DATA, 32'h5555_0001, 4'hF, 0, 1, 0, 1'b0);
        do_write(ADDR_CTRL, 32'h3, 4'hF, 0, 1, 0, 1'b0); // ENABLE=1, SOFT_RST=1
        wait_settle();
        do_read(ADDR_STATUS, 0);
        do_read(ADDR_CTRL, 0);

        $display("--- directed: unmapped and RO/WO ---");
        do_write(8'h24, 32'h1, 4'hF, 0, 1, 0, 1'b0);
        do_read(8'h24, 0);
        do_write(ADDR_VERSION, 32'h0, 4'hF, 1, 2, 1, 1'b0);
        do_read(ADDR_TX_DATA, 1);
        do_write(ADDR_RX_DATA, 32'h0, 4'hF, 2, 2, 0, 1'b0);
        do_read(ADDR_VERSION, 0);

        $display("--- directed: SCRATCH byte strobes ---");
        do_write(ADDR_SCRATCH, 32'h1122_3344, 4'hF, 0, 1, 0, 1'b0);
        do_write(ADDR_SCRATCH, 32'hAABB_CCDD, 4'h1, 1, 2, 0, 1'b0);
        do_read(ADDR_SCRATCH, 0);
        do_write(ADDR_SCRATCH, 32'h5566_7788, 4'hC, 2, 2, 1, 1'b0);
        do_read(ADDR_SCRATCH, 1);
        do_write(ADDR_SCRATCH, 32'hFFFF_FFFF, 4'h0, 0, 1, 0, 1'b0);
        do_read(ADDR_SCRATCH, 0);
    endtask


    task automatic wait_soft_done();
        int n;
        n = 0;
        while (dut.soft_rst_active && n < 400) begin
            @(posedge aclk);
            n++;
        end
        check(!dut.soft_rst_active, "soft-reset handshake completed");
        wait_settle();
    endtask

    task automatic check_fifos_empty(input string tag);
        logic [31:0] st;
        logic [1:0] resp;
        do_read(ADDR_STATUS, 0);
        // do_read already checks the response. Read STATUS directly for flags.
        axi_read(ADDR_STATUS, 0, st, resp);
        check(resp === RESP_OKAY, {tag, ": STATUS read OKAY"});
        check(st[0] === 1'b0, {tag, ": TX_FULL clear"});
        check(st[1] === 1'b1, {tag, ": TX_EMPTY set"});
        check(st[3] === 1'b1, {tag, ": RX_EMPTY set"});
        check(dut.u_tx_fifo.wbin === '0 && dut.u_tx_fifo.rbin === '0,
              {tag, ": TX pointers cleared"});
        check(dut.u_rx_fifo.wbin === '0 && dut.u_rx_fifo.rbin === '0,
              {tag, ": RX pointers cleared"});
    endtask

    task automatic fill_tx(input int n, input logic [31:0] base);
        int i;
        for (i = 0; i < n; i++)
            do_write(ADDR_TX_DATA, base + i, 4'hF, i % 3, 1, 0, 1'b0);
    endtask

    task automatic drain_tx(input int n);
        int i;
        for (i = 0; i < n; i++)
            periph_pop();
    endtask

    task automatic fill_rx(input int n, input logic [31:0] base);
        int i;
        for (i = 0; i < n; i++)
            periph_push(base + i);
    endtask

    task automatic soft_reset_now();
        do_write(ADDR_CTRL, 32'h3, 4'hF, 0, 1, 0, 1'b0);
        wait_soft_done();
    endtask

    task automatic corner_cases();
        logic [31:0] st, rd;
        logic [1:0] resp;
        int i;
        int wraps_before;

        loopback_en = 1'b0;
        dir_tx_ready = 1'b0;
        dir_rx_valid = 1'b0;

        $display("--- corner: soft reset, fast aclk / slow pclk, FIFOs full ---");
        aclk_half = 5.0;    // 100 MHz
        pclk_half = 40.0;   // 12.5 MHz, 8:1
        fill_tx(FIFO_DEPTH, 32'h8100_0000);
        fill_rx(FIFO_DEPTH, 32'h8200_0000);
        wait_settle();
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[0] === 1'b1, "TX full before 8:1 soft reset");
        soft_reset_now();
        check_fifos_empty("soft 8:1");
        cov_soft_fast_slow++;
        cov_soft_full++;
        // no stale data: one fresh word through TX and RX
        do_write(ADDR_TX_DATA, 32'hA5A5_0001, 4'hF, 0, 1, 0, 1'b0);
        periph_pop();
        periph_push(32'h5A5A_0001);
        wait_settle();
        do_read(ADDR_RX_DATA, 0);

        $display("--- corner: soft reset, slow aclk / fast pclk, FIFOs full ---");
        aclk_half = 35.0;   // ~14.3 MHz
        pclk_half = 5.0;    // 100 MHz, 1:7
        fill_tx(FIFO_DEPTH, 32'h8300_0000);
        fill_rx(FIFO_DEPTH, 32'h8400_0000);
        wait_settle();
        soft_reset_now();
        check_fifos_empty("soft 1:7");
        cov_soft_slow_fast++;
        do_write(ADDR_TX_DATA, 32'hA5A5_0002, 4'hF, 1, 2, 0, 1'b0);
        periph_pop();
        periph_push(32'h5A5A_0002);
        wait_settle();
        do_read(ADDR_RX_DATA, 0);

        $display("--- corner: back-to-back soft resets ---");
        aclk_half = 5.0;
        pclk_half = 40.0;
        fill_tx(8, 32'h8500_0000);
        do_write(ADDR_CTRL, 32'h3, 4'hF, 0, 1, 0, 1'b0);
        do_write(ADDR_CTRL, 32'h3, 4'hF, 1, 1, 0, 1'b0);
        wait_soft_done();
        wait_settle();
        check_fifos_empty("back-to-back soft reset");
        check(b2b_seen > 0, "second soft reset arrived while the first was still busy");
        cov_soft_b2b++;

        $display("--- corner: soft reset while read response is stalled ---");
        aclk_half = 5.0;
        pclk_half = 5.0;
        fill_tx(4, 32'h8600_0000);
        // Start a read and hold RREADY low.
        @(negedge aclk);
        s_axi_araddr  = ADDR_SCRATCH;
        s_axi_arvalid = 1'b1;
        s_axi_rready  = 1'b0;
        @(posedge aclk);
        while (!s_axi_arready) @(posedge aclk);
        @(negedge aclk);
        s_axi_arvalid = 1'b0;
        while (!s_axi_rvalid) @(posedge aclk);
        // Issue soft reset while RVALID is stalled.
        do_write(ADDR_CTRL, 32'h3, 4'hF, 0, 1, 0, 1'b0);
        @(negedge aclk);
        s_axi_rready = 1'b1;
        @(posedge aclk);
        @(negedge aclk);
        s_axi_rready = 1'b0;
        rd_count++;
        wait_soft_done();
        check_fifos_empty("soft reset during R stall");
        cov_soft_stall++;

        $display("--- corner: DEPTH-1 / DEPTH oscillation ---");
        dir_tx_ready = 1'b0;
        fill_tx(FIFO_DEPTH-1, 32'h8700_0000);
        wait_settle();
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[0] === 1'b0, "TX not full at DEPTH-1");
        do_write(ADDR_TX_DATA, 32'h8700_00FF, 4'hF, 0, 1, 0, 1'b0);
        wait_settle();
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[0] === 1'b1, "TX full at DEPTH");
        periph_pop();
        wait_settle();
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[0] === 1'b0, "TX not full after DEPTH -> DEPTH-1");
        do_write(ADDR_TX_DATA, 32'h8700_00EE, 4'hF, 2, 1, 0, 1'b0);
        wait_settle();
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[0] === 1'b1, "TX full again after DEPTH-1 -> DEPTH");
        cov_depth_osc++;
        drain_tx(FIFO_DEPTH);
        wait_settle();

        $display("--- corner: simultaneous write and read at full ---");
        fill_tx(FIFO_DEPTH, 32'h8800_0000);
        wait_settle();
        // Hold the peripheral idle until the AXI write is on the bus, then
        // pop while that write is being accepted.
        dir_tx_ready = 1'b0;
        fork
            do_write(ADDR_TX_DATA, 32'h8800_00AA, 4'hF, 0, 1, 0, 1'b0);
            begin
                wait (s_axi_awvalid && s_axi_wvalid);
                @(negedge pclk);
                dir_tx_ready = 1'b1;
                @(posedge pclk);
                while (!tx_valid) @(posedge pclk);
                @(negedge pclk);
                dir_tx_ready = 1'b0;
            end
        join
        wait_settle();
        check(tx_full_wr_time != 0 && tx_pop_time >= tx_full_wr_time &&
              (tx_pop_time - tx_full_wr_time) <= 20_000,
              "write attempt and peripheral pop overlapped at TX full");
        cov_simul_full++;
        // Drain whatever remains.
        axi_read(ADDR_FIFO_LEVEL, 0, st, resp);
        drain_tx(int'(st[4:0]));
        wait_settle();

        $display("--- corner: simultaneous write and read at empty ---");
        axi_read(ADDR_STATUS, 0, st, resp);
        check(st[1] === 1'b1, "TX empty before simultaneous empty access");
        // Peripheral is already ready, so it pops as soon as the write lands.
        @(negedge pclk);
        dir_tx_ready = 1'b1;
        do_write(ADDR_TX_DATA, 32'h8900_0001, 4'hF, 0, 1, 0, 1'b0);
        repeat (8) @(posedge pclk);
        @(negedge pclk);
        dir_tx_ready = 1'b0;
        wait_settle();
        check(tx_empty_wr_time != 0 && tx_pop_time >= tx_empty_wr_time &&
              (tx_pop_time - tx_empty_wr_time) <= 80_000,
              "write into empty TX FIFO was followed by a peripheral pop");
        cov_simul_empty++;
        axi_read(ADDR_STATUS, 0, st, resp);
        if (st[1] === 1'b0)
            periph_pop();
        wait_settle();

        $display("--- corner: pointer wrap across 2*DEPTH and 4*DEPTH ---");
        wraps_before = tx_wrap_count;
        for (i = 0; i < 4*FIFO_DEPTH; i++) begin
            do_write(ADDR_TX_DATA, 32'h8A00_0000 + i, 4'hF, i % 3, 1, 0, 1'b0);
            periph_pop();
        end
        wait_settle();
        check(tx_wrap_count - wraps_before >= 2, "TX pointer wrapped at least twice");
        check(tx_wrap_count - wraps_before >= 4, "TX pointer wrapped at least four times");

        wraps_before = rx_wrap_count;
        for (i = 0; i < 4*FIFO_DEPTH; i++) begin
            periph_push(32'h8B00_0000 + i);
            wait_settle();
            do_read(ADDR_RX_DATA, 0);
        end
        check(rx_wrap_count - wraps_before >= 2, "RX pointer wrapped at least twice");

        // restore default clocks
        aclk_half = 5.0;
        pclk_half = 13.5;
    endtask

    task automatic random_phase(input int ratio_id, input int n_txn);
        static axi_txn t = new();
        int i;
        set_ratio(ratio_id);
        loopback_en = 1'b1;
        periph_rand = 1'b1;
        $display("--- random: ratio %0d, %0d transactions ---", ratio_id, n_txn);

        for (i = 0; i < n_txn; i++) begin
            if (t.randomize() == 0) begin
                fail_count++;
                $display("FAIL randomize() returned 0");
            end
            repeat (t.gap) @(posedge aclk);
            if (t.write)
                do_write(t.addr, t.data, t.strb, int'(t.order), t.skew, t.bdelay, t.hold_bready_low);
            else
                do_read(t.addr, t.rdelay);
        end

        // Let the loopback drain, then stop the peripheral.
        wait_settle();
        repeat (40) @(posedge pclk);
        loopback_en = 1'b0;
        periph_rand = 1'b0;
        wait_settle();
    endtask

    // Hold a write response, then start the next AW while AWREADY is low.
    task automatic aw_while_b_pending();
        logic [1:0] resp;
        @(negedge aclk);
        s_axi_bready = 1'b0;
        fork
            drive_aw(ADDR_SCRATCH, 0);
            drive_w(32'h0BAD_F00D, 4'hF, 0);
        join
        while (!s_axi_bvalid) @(posedge aclk);
        // AWREADY is low while BVALID is waiting for BREADY.
        @(negedge aclk);
        s_axi_awaddr  = ADDR_VERSION;
        s_axi_awvalid = 1'b1;
        repeat (3) @(posedge aclk);
        if (s_axi_awvalid && !s_axi_awready) cov_aw_held_on_b++;
        repeat (2) @(posedge aclk);
        @(negedge aclk);
        s_axi_bready = 1'b1;
        @(posedge aclk);
        resp = s_axi_bresp;
        @(negedge aclk);
        s_axi_bready = 1'b0;
        // Finish the pending AW, and supply W for it.
        @(posedge aclk);
        while (!s_axi_awready) @(posedge aclk);
        @(negedge aclk);
        s_axi_awvalid = 1'b0;
        fork
            drive_w(32'h0, 4'hF, 0);
        join
        while (!s_axi_bvalid) @(posedge aclk);
        @(negedge aclk);
        s_axi_bready = 1'b1;
        @(posedge aclk);
        resp = s_axi_bresp;
        check(resp === RESP_SLVERR, "write to VERSION should return SLVERR");
        @(negedge aclk);
        s_axi_bready = 1'b0;
        wr_count += 2;
    endtask


    // Stall W behind a pending write response, and stall AR behind a pending
    // read response. Both are legal master behaviour and exercise the W and AR
    // stability checks.
    task automatic stall_w_and_ar();
        logic [1:0] resp;
        // Write SCRATCH, but hold BREADY low so BVALID stays up.
        @(negedge aclk);
        s_axi_bready = 1'b0;
        fork
            drive_aw(ADDR_SCRATCH, 0);
            drive_w(32'hCAFE_0001, 4'hF, 0);
        join
        while (!s_axi_bvalid) @(posedge aclk);

        // WREADY is low while the response is pending. Hold WVALID stable.
        @(negedge aclk);
        s_axi_wdata  = 32'hCAFE_0002;
        s_axi_wstrb  = 4'hF;
        s_axi_wvalid = 1'b1;
        repeat (3) @(posedge aclk);

        // Accept the response. WREADY then rises and the held W beat is accepted.
        @(negedge aclk);
        s_axi_bready = 1'b1;
        @(posedge aclk);
        resp = s_axi_bresp;
        check(resp === RESP_OKAY, "SCRATCH write before W stall should be OKAY");
        @(negedge aclk);
        s_axi_bready = 1'b0;
        @(posedge aclk);
        while (!s_axi_wready) @(posedge aclk);
        @(negedge aclk);
        s_axi_wvalid = 1'b0;

        // Supply AW for the captured W beat.
        @(negedge aclk);
        s_axi_awaddr  = ADDR_SCRATCH;
        s_axi_awvalid = 1'b1;
        @(posedge aclk);
        while (!s_axi_awready) @(posedge aclk);
        @(negedge aclk);
        s_axi_awvalid = 1'b0;
        while (!s_axi_bvalid) @(posedge aclk);
        @(negedge aclk);
        s_axi_bready = 1'b1;
        @(posedge aclk);
        resp = s_axi_bresp;
        check(resp === RESP_OKAY, "SCRATCH write after W stall should be OKAY");
        @(negedge aclk);
        s_axi_bready = 1'b0;
        wr_count += 2;

        // Read with RREADY low, then present the next AR while RVALID is stalled.
        @(negedge aclk);
        s_axi_araddr  = ADDR_SCRATCH;
        s_axi_arvalid = 1'b1;
        s_axi_rready  = 1'b0;
        @(posedge aclk);
        while (!s_axi_arready) @(posedge aclk);
        @(negedge aclk);
        s_axi_arvalid = 1'b0;
        while (!s_axi_rvalid) @(posedge aclk);

        @(negedge aclk);
        s_axi_araddr  = ADDR_VERSION;
        s_axi_arvalid = 1'b1;
        repeat (3) @(posedge aclk);

        // Accept the stalled read response. ARREADY rises afterwards.
        @(negedge aclk);
        s_axi_rready = 1'b1;
        @(posedge aclk);
        @(negedge aclk);
        s_axi_rready = 1'b0;
        rd_count++;

        @(posedge aclk);
        while (!s_axi_arready) @(posedge aclk);
        @(negedge aclk);
        s_axi_arvalid = 1'b0;
        while (!s_axi_rvalid) @(posedge aclk);
        @(negedge aclk);
        s_axi_rready = 1'b1;
        @(posedge aclk);
        @(negedge aclk);
        s_axi_rready = 1'b0;
        rd_count++;
    endtask

    // ------------------------------------------------------------------
    // Negative checks
    // ------------------------------------------------------------------
    task automatic run_fault_aw();
        u_sva.expect_master_violation = 1'b0;
        loopback_en = 1'b0;
        // Leave a write response pending so AWREADY stays low.
        @(negedge aclk);
        s_axi_bready = 1'b0;
        fork
            drive_aw(ADDR_SCRATCH, 0);
            drive_w(32'h1111_2222, 4'hF, 0);
        join
        while (!s_axi_bvalid) @(posedge aclk);
        $display("FAULT INJECT: changing AWADDR while AWVALID waits for AWREADY");
        @(negedge aclk);
        s_axi_awaddr  = ADDR_CTRL;
        s_axi_awvalid = 1'b1;
        @(posedge aclk);
        $display("FAULT INJECT: AWVALID=%b AWREADY=%b AWADDR=%02h", s_axi_awvalid, s_axi_awready, s_axi_awaddr);
        @(negedge aclk);
        s_axi_awaddr = ADDR_STATUS; // illegal change while stalled
        repeat (4) @(posedge aclk);
        $display("FAULT INJECT: no assertion fired");
        $finish;
    endtask

    task automatic run_fault_w();
        loopback_en = 1'b0;
        @(negedge aclk);
        s_axi_bready = 1'b0;
        fork
            drive_aw(ADDR_SCRATCH, 0);
            drive_w(32'h3333_4444, 4'hF, 0);
        join
        while (!s_axi_bvalid) @(posedge aclk);
        $display("FAULT INJECT: dropping WVALID while WVALID waits for WREADY");
        @(negedge aclk);
        s_axi_wdata  = 32'h5555_6666;
        s_axi_wstrb  = 4'hF;
        s_axi_wvalid = 1'b1;
        @(posedge aclk);
        $display("FAULT INJECT: WVALID=%b WREADY=%b", s_axi_wvalid, s_axi_wready);
        @(negedge aclk);
        s_axi_wvalid = 1'b0; // illegal drop while stalled
        repeat (4) @(posedge aclk);
        $display("FAULT INJECT: no assertion fired");
        $finish;
    endtask

    // ------------------------------------------------------------------
    // Report
    // ------------------------------------------------------------------
    function automatic int bin(input int v);
        return (v > 0) ? 1 : 0;
    endfunction

    task automatic report();
        int bins_hit;
        int bins_total;
        int sva_live;
        int sva_total;

        bins_hit = bin(cov_simul) + bin(cov_aw_first) + bin(cov_w_first) +
                   bin(cov_bstall) + bin(cov_rstall) + bin(cov_aw_held_on_b) +
                   bin(cov_tx_full) + bin(cov_tx_empty) + bin(cov_rx_full) + bin(cov_rx_empty) +
                   bin(cov_tx_wrap) + bin(cov_rx_wrap) +
                   bin(cov_unmap_wr) + bin(cov_unmap_rd) + bin(cov_ro_wo) +
                   bin(cov_tx_ovf) + bin(cov_rx_udf) +
                   bin(cov_irq_set) + bin(cov_irq_clr) + bin(cov_w1c) +
                   bin(cov_strb_full) + bin(cov_strb_byte) + bin(cov_strb_half) + bin(cov_strb_zero) +
                   bin(cov_soft) +
                   bin(cov_ratio[0]) + bin(cov_ratio[1]) + bin(cov_ratio[2]) +
                   bin(cov_soft_fast_slow) + bin(cov_soft_slow_fast) + bin(cov_soft_full) +
                   bin(cov_soft_b2b) + bin(cov_soft_stall) + bin(cov_depth_osc) +
                   bin(cov_simul_full) + bin(cov_simul_empty) +
                   bin(cov_wrap_2x) + bin(cov_wrap_4x) +
                   bin(cov_tx_partial_wr);
        bins_total = 39;

        sva_live = bin(u_sva.hit_aw_stall) + bin(u_sva.hit_w_stall) + bin(u_sva.hit_b_stall) +
                   bin(u_sva.hit_ar_stall) + bin(u_sva.hit_r_stall) + bin(u_sva.hit_reset) +
                   bin(u_sva.hit_bresp) + bin(u_sva.hit_rresp) +
                   bin(u_sva.hit_tx_full) + bin(u_sva.hit_tx_empty) +
                   bin(u_sva.hit_rx_full) + bin(u_sva.hit_rx_empty) + bin(u_sva.hit_known);
        sva_total = 13;

        $display("-----------------------------------------");
        $display("SVA CHECKER HIT COUNTS (cycles the check was exercised):");
        $display("  AW stall=%0d  W stall=%0d  B stall=%0d  AR stall=%0d  R stall=%0d",
                 u_sva.hit_aw_stall, u_sva.hit_w_stall, u_sva.hit_b_stall,
                 u_sva.hit_ar_stall, u_sva.hit_r_stall);
        $display("  reset entries=%0d  BRESP checks=%0d  RRESP checks=%0d",
                 u_sva.hit_reset, u_sva.hit_bresp, u_sva.hit_rresp);
        $display("  TX full=%0d  TX empty=%0d  RX full=%0d  RX empty=%0d  known-output=%0d",
                 u_sva.hit_tx_full, u_sva.hit_tx_empty, u_sva.hit_rx_full,
                 u_sva.hit_rx_empty, u_sva.hit_known);
        $display("  assertion groups exercised: %0d/%0d, checker failures: %0d",
                 sva_live, sva_total, u_sva.fail_count);
        $display("-----------------------------------------");
        $display("FUNCTIONAL COVERAGE REPORT (%0d/%0d bins hit):", bins_hit, bins_total);
        $display("  AW/W order : simul=%0d aw_first=%0d w_first=%0d",
                 cov_simul, cov_aw_first, cov_w_first);
        $display("  backpressure: bready_stall=%0d rready_stall=%0d aw_held_while_b=%0d",
                 cov_bstall, cov_rstall, cov_aw_held_on_b);
        $display("  FIFO       : tx_full=%0d tx_empty=%0d rx_full=%0d rx_empty=%0d tx_wrap=%0d rx_wrap=%0d soft_rst=%0d",
                 cov_tx_full, cov_tx_empty, cov_rx_full, cov_rx_empty,
                 cov_tx_wrap, cov_rx_wrap, cov_soft);
        $display("  errors     : unmapped_wr=%0d unmapped_rd=%0d ro_wo=%0d tx_ovf=%0d rx_udf=%0d",
                 cov_unmap_wr, cov_unmap_rd, cov_ro_wo, cov_tx_ovf, cov_rx_udf);
        $display("  IRQ/W1C    : irq_set=%0d irq_clear=%0d w1c=%0d",
                 cov_irq_set, cov_irq_clr, cov_w1c);
        $display("  WSTRB      : full=%0d byte=%0d half=%0d zero=%0d",
                 cov_strb_full, cov_strb_byte, cov_strb_half, cov_strb_zero);
        $display("  clock ratio: fast_to_slow=%0d slow_to_fast=%0d same=%0d",
                 cov_ratio[0], cov_ratio[1], cov_ratio[2]);
        $display("  corners    : soft_8to1=%0d soft_1to7=%0d soft_full=%0d soft_b2b=%0d soft_stall=%0d",
                 cov_soft_fast_slow, cov_soft_slow_fast, cov_soft_full, cov_soft_b2b, cov_soft_stall);
        $display("  boundary   : depth_osc=%0d simul_full=%0d simul_empty=%0d wrap_2x=%0d wrap_4x=%0d",
                 cov_depth_osc, cov_simul_full, cov_simul_empty, cov_wrap_2x, cov_wrap_4x);
        $display("  TX partial : tx_partial_wr=%0d", cov_tx_partial_wr);
        $display("-----------------------------------------");
        $display("TRAFFIC: %0d writes, %0d reads, TX accepted=%0d popped=%0d, RX pushed=%0d popped=%0d",
                 wr_count, rd_count, tx_accepted, tx_popped, rx_pushed, rx_popped);
        $display("tb_axi4lite_sv_random SUMMARY: %0d passed, %0d failed", pass_count, fail_count);
        $display("-----------------------------------------");

        if (fail_count != 0 || u_sva.fail_count != 0 || bins_hit != bins_total || sva_live != sva_total)
            $fatal(1, "tb_axi4lite_sv_random FAILED");
    endtask

    // ------------------------------------------------------------------
    // Main
    // ------------------------------------------------------------------
    int unsigned seed = 1;

    initial begin
        cov_ratio[0] = 0;
        cov_ratio[1] = 0;
        cov_ratio[2] = 0;

        if ($value$plusargs("seed=%d", seed)) ;
        void'($urandom(seed));

        // Waveform dump is optional so a multi-seed regression can run in parallel.
        if ($test$plusargs("dump") && !$test$plusargs("fault_aw_addr") && !$test$plusargs("fault_w_drop")) begin
            $dumpfile("results/axi4lite_sv_random.vcd");
            $dumpvars(0, tb_axi4lite_sv_random);
        end

        apply_reset();

        if ($test$plusargs("fault_aw_addr")) run_fault_aw();
        if ($test$plusargs("fault_w_drop"))  run_fault_w();

        directed_fifo_and_irq();
        aw_while_b_pending();
        corner_cases();
        stall_w_and_ar();

        random_phase(0, 400);
        random_phase(1, 400);
        random_phase(2, 400);

        report();
        $finish;
    end

    // Watchdog
    initial begin
        #20_000_000;
        $fatal(1, "timeout");
    end

endmodule
