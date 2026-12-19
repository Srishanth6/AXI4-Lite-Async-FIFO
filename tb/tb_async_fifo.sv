// tb_async_fifo.sv
// Self-checking testbench for async_fifo + rst_sync.
// Covers reset state, full/empty boundaries, overflow/underflow protection,
// pointer wrap-around, mid-stream reset recovery, and randomized traffic across
// 3 clock ratios (fast-to-slow, slow-to-fast, same-clock).

`timescale 1ns / 1ps

module tb_async_fifo;

    localparam int DATA_WIDTH = 32;
    localparam int ADDR_WIDTH = 4;
    localparam int DEPTH      = (1 << ADDR_WIDTH);

    // Clocks and external async reset
    logic wclk = 1'b0;
    logic rclk = 1'b0;
    logic arst_n = 1'b0;

    real wclk_half = 5.0;   // 100 MHz default
    real rclk_half = 5.0;   // 100 MHz default

    always #(wclk_half) wclk = ~wclk;
    always #(rclk_half) rclk = ~rclk;

    // Synchronized domain resets
    logic wrst_n;
    logic rrst_n;

    rst_sync #(.STAGES(2)) u_wrst_sync (
        .clk    (wclk),
        .arst_n (arst_n),
        .srst_n (wrst_n)
    );

    rst_sync #(.STAGES(2)) u_rrst_sync (
        .clk    (rclk),
        .arst_n (arst_n),
        .srst_n (rrst_n)
    );

    // DUT signals
    logic                  winc  = 1'b0;
    logic [DATA_WIDTH-1:0] wdata = '0;
    logic                  wfull;
    logic [ADDR_WIDTH:0]   wlevel;

    logic                  rinc  = 1'b0;
    logic [DATA_WIDTH-1:0] rdata;
    logic                  rempty;
    logic [ADDR_WIDTH:0]   rlevel;

    async_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) dut (
        .wclk   (wclk),
        .wrst_n (wrst_n),
        .winc   (winc),
        .wdata  (wdata),
        .wfull  (wfull),
        .wlevel (wlevel),
        .rclk   (rclk),
        .rrst_n (rrst_n),
        .rinc   (rinc),
        .rdata  (rdata),
        .rempty (rempty),
        .rlevel (rlevel)
    );

    // -------------------------------------------------------------------------
    // Golden reference ring buffer & counters
    // -------------------------------------------------------------------------
    localparam int Q_SIZE = 2048;
    logic [DATA_WIDTH-1:0] ref_q [0:Q_SIZE-1];
    int ref_head  = 0;
    int ref_tail  = 0;
    int ref_count = 0;

    int pass_count   = 0;
    int fail_count   = 0;
    int assert_count = 0;

    // Deterministic xorshift32 PRNG (identical across Icarus and Verilator)
    logic [31:0] prng_state = 32'h1357_9BDF;
    function automatic logic [31:0] next_rand();
        logic [31:0] x;
        x = prng_state;
        x = x ^ (x << 13);
        x = x ^ (x >> 17);
        x = x ^ (x << 5);
        prng_state = x;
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

    task automatic q_reset();
        ref_head  = 0;
        ref_tail  = 0;
        ref_count = 0;
    endtask

    task automatic q_push(input logic [DATA_WIDTH-1:0] val);
        ref_q[ref_tail] = val;
        ref_tail = (ref_tail + 1) % Q_SIZE;
        ref_count = ref_count + 1;
    endtask

    task automatic q_pop_and_check(input logic [DATA_WIDTH-1:0] got, input string tag);
        logic [DATA_WIDTH-1:0] exp;
        if (ref_count == 0) begin
            fail_count = fail_count + 1;
            $display("FAIL [%0t]: %s popped 0x%08x when reference queue empty", $time, tag, got);
        end else begin
            exp = ref_q[ref_head];
            ref_head = (ref_head + 1) % Q_SIZE;
            ref_count = ref_count - 1;
            if (got === exp) begin
                pass_count = pass_count + 1;
            end else begin
                fail_count = fail_count + 1;
                $display("FAIL [%0t]: %s data mismatch exp=0x%08x got=0x%08x", $time, tag, exp, got);
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Continuous protocol assertions
    // -------------------------------------------------------------------------
    always @(posedge wclk) begin
        if (wrst_n) begin
            assert_count = assert_count + 1;
            if (wlevel > DEPTH[ADDR_WIDTH:0]) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: wlevel=%0d exceeds DEPTH=%0d", $time, wlevel, DEPTH);
            end
            if (wfull === 1'bx) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: wfull is X", $time);
            end
        end
    end

    always @(posedge rclk) begin
        if (rrst_n) begin
            assert_count = assert_count + 1;
            if (rlevel > DEPTH[ADDR_WIDTH:0]) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: rlevel=%0d exceeds DEPTH=%0d", $time, rlevel, DEPTH);
            end
            if (rempty === 1'bx) begin
                fail_count = fail_count + 1;
                $display("ASSERT FAIL [%0t]: rempty is X", $time);
            end
        end
    end

    // -------------------------------------------------------------------------
    // Helper tasks
    // -------------------------------------------------------------------------
    task automatic apply_reset();
        winc   = 1'b0;
        rinc   = 1'b0;
        wdata  = '0;
        arst_n = 1'b0;
        q_reset();
        repeat (4) @(posedge wclk);
        repeat (4) @(posedge rclk);
        arst_n = 1'b1;
        // Wait for both reset synchronizers to release
        wait (wrst_n == 1'b1 && rrst_n == 1'b1);
        repeat (2) @(posedge wclk);
        repeat (2) @(posedge rclk);
    endtask

    task automatic write_word(input logic [DATA_WIDTH-1:0] val);
        @(negedge wclk);
        winc  = 1'b1;
        wdata = val;
        @(posedge wclk);
        #1;
        winc  = 1'b0;
    endtask

    task automatic read_word(output logic [DATA_WIDTH-1:0] val);
        @(negedge rclk);
        rinc = 1'b1;
        @(posedge rclk);
        val = rdata;
        #1;
        rinc = 1'b0;
    endtask

    task automatic run_random_stress(
        input real   w_half,
        input real   r_half,
        input int    num_words,
        input string label
    );
        int sent;
        int recvd;
        int guard;
        logic [31:0] word_val;
        logic [31:0] rnd_w;
        logic [31:0] rnd_r;
        logic        do_w;
        logic        do_r;
        logic [DATA_WIDTH-1:0] popped;

        wclk_half = w_half;
        rclk_half = r_half;
        apply_reset();

        sent  = 0;
        recvd = 0;
        guard = 0;

        fork
            // Writer thread
            begin
                while (sent < num_words) begin
                    @(negedge wclk);
                    rnd_w = next_rand();
                    do_w  = !wfull && (rnd_w[1:0] != 2'b00);
                    if (do_w) begin
                        word_val = {16'(sent), rnd_w[15:0]};
                        winc  = 1'b1;
                        wdata = word_val;
                        @(posedge wclk);
                        q_push(word_val);
                        sent = sent + 1;
                    end else begin
                        winc = 1'b0;
                        @(posedge wclk);
                    end
                end
                @(negedge wclk);
                winc = 1'b0;
            end

            // Reader thread
            begin
                while (recvd < num_words && guard <= num_words * 50) begin
                    @(negedge rclk);
                    rnd_r = next_rand();
                    do_r  = !rempty && (rnd_r[1:0] != 2'b00);
                    if (do_r) begin
                        rinc = 1'b1;
                        @(posedge rclk);
                        popped = rdata;
                        q_pop_and_check(popped, label);
                        recvd = recvd + 1;
                    end else begin
                        rinc = 1'b0;
                        @(posedge rclk);
                    end
                    guard = guard + 1;
                    if (guard > num_words * 50) begin
                        fail_count = fail_count + 1;
                        $display("FAIL [%0t]: %s reader timeout at %0d/%0d", $time, label, recvd, num_words);
                    end
                end
                @(negedge rclk);
                rinc = 1'b0;
            end
        join

        repeat (4) @(posedge wclk);
        repeat (4) @(posedge rclk);
        check(rempty == 1'b1, {label, ": empty after drain"});
        check(wfull  == 1'b0, {label, ": not full after drain"});
        check(wlevel == '0,   {label, ": wlevel == 0 after drain"});
        check(rlevel == '0,   {label, ": rlevel == 0 after drain"});
    endtask

    // -------------------------------------------------------------------------
    // Main test sequence
    // -------------------------------------------------------------------------
    initial begin
        logic [DATA_WIDTH-1:0] rd_val;
        int i;

        $display("=== Starting tb_async_fifo ===");

        // 1. Reset state check
        apply_reset();
        check(rempty == 1'b1, "Reset: rempty == 1");
        check(wfull  == 1'b0, "Reset: wfull == 0");
        check(wlevel == '0,   "Reset: wlevel == 0");
        check(rlevel == '0,   "Reset: rlevel == 0");

        // 2. Fill to full + overflow protection
        for (i = 0; i < DEPTH; i = i + 1) begin
            check(wfull == 1'b0, "Fill: wfull low before capacity");
            write_word(32'hA000_0000 + i);
            q_push(32'hA000_0000 + i);
        end
        check(wfull == 1'b1, "Fill: wfull asserted at DEPTH");
        check(wlevel == DEPTH[ADDR_WIDTH:0], "Fill: wlevel == DEPTH");

        // Extra writes while full must be ignored
        write_word(32'hDEAD_BEEF);
        write_word(32'hBAD0_CAFE);
        check(wfull == 1'b1, "Overflow guard: wfull stays high");

        // Wait for pointer sync to read domain
        repeat (4) @(posedge rclk);
        check(rempty == 1'b0, "Sync: rempty low after writes");
        check(rlevel == DEPTH[ADDR_WIDTH:0], "Sync: rlevel == DEPTH");

        // 3. Drain to empty + underflow protection
        for (i = 0; i < DEPTH; i = i + 1) begin
            check(rempty == 1'b0, "Drain: rempty low while data remains");
            read_word(rd_val);
            q_pop_and_check(rd_val, "Drain");
        end
        check(rempty == 1'b1, "Drain: rempty asserted after DEPTH reads");
        check(rlevel == '0,   "Drain: rlevel == 0");

        // Extra read while empty must not underflow
        read_word(rd_val);
        check(rempty == 1'b1, "Underflow guard: rempty stays high");

        repeat (4) @(posedge wclk);
        check(wfull == 1'b0, "Sync: wfull low after drain");
        check(wlevel == '0,  "Sync: wlevel == 0 after drain");

        // 4. Pointer wrap-around across multiple full cycles (48 words)
        for (i = 0; i < 48; i = i + 1) begin
            write_word(32'h5500_0000 + i);
            q_push(32'h5500_0000 + i);
            repeat (3) @(posedge rclk);
            read_word(rd_val);
            q_pop_and_check(rd_val, "WrapAround");
        end
        repeat (4) @(posedge wclk);
        check(rempty == 1'b1 && wfull == 1'b0, "WrapAround: clean empty state");

        // 5. Mid-stream reset recovery
        for (i = 0; i < 5; i = i + 1) begin
            write_word(32'h7700_0000 + i);
        end
        repeat (3) @(posedge rclk);
        check(rempty == 1'b0, "MidReset: non-empty before reset");
        apply_reset();
        check(rempty == 1'b1 && wfull == 1'b0 && wlevel == '0 && rlevel == '0,
              "MidReset: pointers and flags cleared");
        write_word(32'h1234_5678);
        q_push(32'h1234_5678);
        repeat (4) @(posedge rclk);
        read_word(rd_val);
        q_pop_and_check(rd_val, "PostReset");

        // 6. Randomized stress across 3 clock ratios
        run_random_stress(5.0,  13.5, 200, "Fast2Slow_100M_37M");
        run_random_stress(12.5, 4.4,  200, "Slow2Fast_40M_114M");
        run_random_stress(5.0,  5.0,  200, "SameClk_100M_100M");

        $display("-----------------------------------------");
        $display("tb_async_fifo SUMMARY: %0d passed, %0d failed (%0d assertion checks)",
                 pass_count, fail_count, assert_count);
        $display("-----------------------------------------");
        if (fail_count != 0) begin
            $fatal(1, "tb_async_fifo FAILED");
        end
        $finish;
    end

endmodule
