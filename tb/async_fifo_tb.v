`timescale 1ns/1ps
//============================================================================
// Self-checking testbench for async_fifo (Top_Module.v)
//
// Folder layout:   Async_Fifo/rtl/*.v   <- DUT
//                  Async_Fifo/tb/async_fifo_tb.v   <- this file
//                  Async_Fifo/sim/      <- run simulator from here
//
// Do NOT `include the RTL here; pass ../rtl/Top_Module.v on the command line
// with -I ../rtl (Top_Module.v includes its sub-modules itself).
//
// Tests:
//  1  Reset values (full=0, empty=1, pointers=0)
//  2  Single write / single read
//  3  Fill to full: full must be 0 until the DEPTH-th write, then 1
//  4  Overflow: writes while full are ignored, pointer does not move
//  5  Drain to empty: FIFO order, empty must be 0 until last read, then 1
//  6  Underflow: reads while empty are ignored, pointer does not move
//  7  Pointer wrap-around: fill/drain starting from every pointer offset
//  8  Full -> not full -> full again (one slot freed / refilled)
//  9  Empty -> not empty -> empty again
// 10  Simultaneous read & write (equal clocks, continuous)
// 11  Random traffic: fast writer / slow reader (hits full)
// 12  Random traffic: slow writer / fast reader (hits empty)
// 13  Random traffic: equal clocks, odd phase offset
// 14  Random traffic: near-equal clocks (drifting phase)
// 15  Asynchronous reset in the middle of traffic, then normal operation
// 16  Reset while full, then refill
//
// A scoreboard (reference model) checks every word read, the full/empty
// flags are checked for safety (never late) and, where the design has no
// synchronizer lag, for exactness.
//============================================================================
module async_fifo_tb;

    //------------------------------------------------------------------
    // Parameters (keep in sync with the DUT instance)
    //------------------------------------------------------------------
    parameter DEPTH      = 32;
    parameter DATA_WIDTH = 8;
    localparam PTR_WIDTH = $clog2(DEPTH) + 1;
    localparam SB_SIZE   = 8192;           // scoreboard circular size (>> DEPTH)

    //------------------------------------------------------------------
    // DUT signals
    //------------------------------------------------------------------
    reg                   w_clk, r_clk;
    reg                   w_rst_n, r_rst_n;
    reg                   w_en, r_en;
    reg  [DATA_WIDTH-1:0] w_data;
    wire [DATA_WIDTH-1:0] r_data;
    wire                  full, empty;

    async_fifo #(.DEPTH(DEPTH), .DATA_WIDTH(DATA_WIDTH)) dut (
        .w_clk   (w_clk),
        .w_rst_n (w_rst_n),
        .w_en    (w_en),
        .r_clk   (r_clk),
        .r_rst_n (r_rst_n),
        .r_en    (r_en),
        .w_data  (w_data),
        .r_data  (r_data),
        .full    (full),
        .empty   (empty)
    );

    //------------------------------------------------------------------
    // Clocks (half-periods can be changed between tests)
    //------------------------------------------------------------------
    real w_half = 5.0;     // 100 MHz
    real r_half = 7.0;     // ~71 MHz

    initial w_clk = 1'b0;
    initial r_clk = 1'b0;
    always #(w_half) w_clk = ~w_clk;
    always #(r_half) r_clk = ~r_clk;

    //------------------------------------------------------------------
    // Bookkeeping
    //------------------------------------------------------------------
    integer errors      = 0;
    integer checks      = 0;
    integer test_num    = 0;
    integer total_wr    = 0;      // accepted writes (whole sim)
    integer total_rd    = 0;      // accepted reads  (whole sim)
    integer saw_full    = 0;      // # of cycles full   was observed
    integer saw_empty   = 0;      // # of cycles empty  was observed
    reg     tb_active   = 1'b0;   // flag checks enabled (after first reset)

    task check;
        input        cond;
        input [8*64-1:0] msg;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("[%0t] ERROR (test %0d): %0s", $time, test_num, msg);
                if (errors >= 50) begin
                    $display("Too many errors (50) - aborting simulation.");
                    $display(" RESULT: *** FAIL ***");
                    $finish;
                end
            end
        end
    endtask

    //------------------------------------------------------------------
    // Scoreboard / reference model
    //------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] sb_mem [0:SB_SIZE-1];
    integer sb_wr_idx = 0;                // accepted writes since last reset
    integer sb_rd_idx = 0;                // accepted reads  since last reset
    wire signed [31:0] sb_count = sb_wr_idx - sb_rd_idx;   // words currently held (model)

    reg                  rd_pending = 1'b0;   // a read was accepted last r_clk edge
    reg [DATA_WIDTH-1:0] rd_expected;

    // ---- write side monitor: samples PRE-edge values (DUT uses NBAs,
    //      the TB drives on negedge, so there are no races) -------------
    always @(posedge w_clk) begin
        if (w_rst_n && w_en && !full) begin
            sb_mem[sb_wr_idx % SB_SIZE] = w_data;
            sb_wr_idx = sb_wr_idx + 1;
            total_wr  = total_wr + 1;
        end
    end

    // ---- read side monitor ---------------------------------------------
    always @(posedge r_clk) begin
        // r_data now holds the value captured at the previous accepted read
        if (rd_pending) begin
            check(r_data === rd_expected, "r_data mismatch vs scoreboard");
            if (r_data !== rd_expected)
                $display("        expected %h, got %h (read #%0d)",
                         rd_expected, r_data, sb_rd_idx);
            rd_pending = 1'b0;
        end
        if (r_rst_n && r_en && !empty) begin
            // Safety: reading something that was never written == underflow
            check(sb_rd_idx < sb_wr_idx, "UNDERFLOW: read accepted with model empty");
            rd_expected = sb_mem[sb_rd_idx % SB_SIZE];
            rd_pending  = 1'b1;
            sb_rd_idx   = sb_rd_idx + 1;
            total_rd    = total_rd + 1;
        end
    end

    // ---- flag safety checks (sampled on negedge, DUT already settled) ---
    // full  must be 1 whenever the FIFO really holds DEPTH words
    // empty must be 1 whenever the FIFO really holds 0 words
    // (flags may be conservative because of the 2-FF synchronizers)
    always @(negedge w_clk) begin
        if (tb_active && w_rst_n) begin
            if (sb_count == DEPTH) check(full  === 1'b1, "full not asserted when FIFO holds DEPTH words");
            check(sb_count <= DEPTH, "OVERFLOW: model holds more than DEPTH words");
            if (full === 1'b1) saw_full = saw_full + 1;
        end
    end
    always @(negedge r_clk) begin
        if (tb_active && r_rst_n) begin
            if (sb_count == 0) check(empty === 1'b1, "empty not asserted when FIFO is empty");
            if (empty === 1'b1) saw_empty = saw_empty + 1;
        end
    end

    //------------------------------------------------------------------
    // Low-level drive tasks (all drive on the NEGEDGE of their clock)
    //------------------------------------------------------------------
    task wr_idle;                          // one idle write cycle
        begin
            @(negedge w_clk);
            w_en = 1'b0;
        end
    endtask

    task wr_one;                           // one write attempt (even if full)
        input [DATA_WIDTH-1:0] d;
        begin
            @(negedge w_clk);
            w_en   = 1'b1;
            w_data = d;
            @(negedge w_clk);              // hold for exactly one posedge
            w_en   = 1'b0;
        end
    endtask

    task rd_one;                           // one read attempt (even if empty)
        begin
            @(negedge r_clk);
            r_en = 1'b1;
            @(negedge r_clk);
            r_en = 1'b0;
        end
    endtask

    // Write n words back-to-back (one per w_clk), data from running counter.
    reg [DATA_WIDTH-1:0] wdata_cnt = 0;
    task wr_burst;
        input integer n;
        integer i;
        begin
            @(negedge w_clk);
            for (i = 0; i < n; i = i + 1) begin
                w_en   = 1'b1;
                w_data = wdata_cnt;
                wdata_cnt = wdata_cnt + 8'd37;      // odd step -> walks through all 256 values
                @(negedge w_clk);
            end
            w_en = 1'b0;
        end
    endtask

    // Read n words back-to-back (one per r_clk)
    task rd_burst;
        input integer n;
        integer i;
        begin
            @(negedge r_clk);
            for (i = 0; i < n; i = i + 1) begin
                r_en = 1'b1;
                @(negedge r_clk);
            end
            r_en = 1'b0;
        end
    endtask

    // Idle both domains for a few cycles so synchronizers settle
    task settle;
        begin
            repeat (6) @(negedge w_clk);
            repeat (6) @(negedge r_clk);
        end
    endtask

    // Read everything that is currently readable, one word per r_clk,
    // only while empty is low. Returns after empty is observed high.
    task drain_all;
        integer guard;
        begin
            guard = 0;
            @(negedge r_clk);
            while (!empty && guard < 4*DEPTH) begin
                r_en = 1'b1;
                @(negedge r_clk);
                guard = guard + 1;
            end
            r_en = 1'b0;
            check(guard < 4*DEPTH, "drain_all did not reach empty");
            repeat (3) @(negedge r_clk);   // let last r_data be checked
        end
    endtask

    // Wait (bounded) for a flag to reach a value
    task wait_full_is;
        input val;
        integer g;
        begin
            g = 0;
            while (full !== val && g < 20) begin @(negedge w_clk); g = g + 1; end
            check(full === val, "timeout waiting for full flag");
        end
    endtask
    task wait_empty_is;
        input val;
        integer g;
        begin
            g = 0;
            while (empty !== val && g < 20) begin @(negedge r_clk); g = g + 1; end
            check(empty === val, "timeout waiting for empty flag");
        end
    endtask

    // Full reset of both domains + scoreboard
    task do_reset;
        begin
            w_en = 1'b0;  r_en = 1'b0;
            w_rst_n = 1'b0;  r_rst_n = 1'b0;
            repeat (4) @(negedge w_clk);
            repeat (4) @(negedge r_clk);
            sb_wr_idx  = 0;
            sb_rd_idx  = 0;
            rd_pending = 1'b0;
            #1;
            w_rst_n = 1'b1;
            r_rst_n = 1'b1;
            repeat (4) @(negedge w_clk);
            repeat (4) @(negedge r_clk);
        end
    endtask

    task start_test;
        input [8*64-1:0] name;
        begin
            test_num = test_num + 1;
            $display("--------------------------------------------------");
            $display("[%0t] TEST %0d : %0s", $time, test_num, name);
        end
    endtask

    //------------------------------------------------------------------
    // Randomised concurrent traffic. Writer and reader run as separate
    // forked threads with independent enable probabilities (0..100 %).
    // n_wr words are *attempted-to-be-accepted*; the reader keeps going
    // until the scoreboard is empty again.
    //------------------------------------------------------------------
    task random_traffic;
        input integer n_wr;          // number of words to push
        input integer wr_prob;       // % chance of w_en per cycle
        input integer rd_prob;       // % chance of r_en per cycle
        integer pushed;
        reg     wr_done;
        integer idle_guard;
        begin
            pushed  = 0;
            wr_done = 1'b0;
            fork
                // ---------------- writer ----------------
                begin : wthread
                    while (pushed < n_wr) begin
                        @(negedge w_clk);
                        if (($urandom % 100) < wr_prob) begin
                            w_en   = 1'b1;
                            w_data = $urandom;
                            // count only if it will be accepted (full low now)
                            if (!full) pushed = pushed + 1;
                        end else begin
                            w_en = 1'b0;
                        end
                    end
                    @(negedge w_clk);
                    w_en    = 1'b0;
                    wr_done = 1'b1;
                end
                // ---------------- reader ----------------
                begin : rthread
                    idle_guard = 0;
                    while (!(wr_done && empty && sb_count == 0)) begin
                        @(negedge r_clk);
                        r_en = (($urandom % 100) < rd_prob);
                        idle_guard = idle_guard + 1;
                        if (idle_guard > 200000) begin
                            check(1'b0, "random_traffic watchdog (reader)");
                            disable rthread;
                        end
                    end
                    @(negedge r_clk);
                    r_en = 1'b0;
                end
            join
            repeat (4) @(negedge r_clk);
        end
    endtask

    //------------------------------------------------------------------
    // Main sequence
    //------------------------------------------------------------------
    integer i, k;
    reg [PTR_WIDTH-1:0]  wp_snap, rp_snap;

    initial begin
        $dumpfile("async_fifo_tb.vcd");
        $dumpvars(0, async_fifo_tb);

        w_en = 0; r_en = 0; w_data = 0;
        w_rst_n = 1'b1; r_rst_n = 1'b1;       // start with reset *de-asserted*
        #3;                                    // then assert asynchronously
        w_rst_n = 1'b0; r_rst_n = 1'b0;

        //==================================================================
        start_test("Reset values");
        //==================================================================
        repeat (3) @(negedge w_clk);
        repeat (3) @(negedge r_clk);
        check(full  === 1'b0, "full should be 0 in reset");
        check(empty === 1'b1, "empty should be 1 in reset");
        check(dut.w_ptr_b === 0 && dut.w_ptr_gr === 0, "write pointers not 0 in reset");
        check(dut.r_ptr_b === 0 && dut.r_ptr_gr === 0, "read pointers not 0 in reset");
        w_rst_n = 1'b1; r_rst_n = 1'b1;
        repeat (4) @(negedge w_clk);
        repeat (4) @(negedge r_clk);
        tb_active = 1'b1;
        check(full  === 1'b0, "full should be 0 after reset");
        check(empty === 1'b1, "empty should be 1 after reset");

        //==================================================================
        start_test("Single write then single read");
        //==================================================================
        wr_one(8'hA5);
        wait_empty_is(1'b0);                      // data crosses clock domain
        check(empty === 1'b0, "empty should deassert after a write");
        check(full  === 1'b0, "full must stay 0 with 1 word");
        rd_one;
        repeat (3) @(negedge r_clk);
        wait_empty_is(1'b1);
        check(empty === 1'b1, "empty should assert after reading last word");

        //==================================================================
        start_test("Fill to full (flag must be exact, no reads)");
        //==================================================================
        do_reset;
        @(negedge w_clk);
        for (i = 0; i < DEPTH; i = i + 1) begin
            // before this write, FIFO holds i words -> full must be 0
            check(full === 1'b0, "full asserted too early");
            w_en = 1'b1; w_data = $urandom;
            @(negedge w_clk);
        end
        w_en = 1'b0;
        check(full === 1'b1, "full not asserted after DEPTH writes");
        check(sb_count == DEPTH, "model count != DEPTH");
        wait_empty_is(1'b0);

        //==================================================================
        start_test("Overflow: writes while full are ignored");
        //==================================================================
        wp_snap = dut.w_ptr_b;
        for (i = 0; i < 6; i = i + 1) wr_one(8'hF0 + i);
        check(full === 1'b1, "full dropped during overflow attempts");
        check(dut.w_ptr_b === wp_snap, "write pointer moved while full");
        check(sb_count == DEPTH, "model count changed during overflow");
        // Back-to-back overflow attempts too
        @(negedge w_clk);
        w_en = 1'b1; w_data = 8'h5A;
        repeat (5) @(negedge w_clk);
        w_en = 1'b0;
        check(dut.w_ptr_b === wp_snap, "write pointer moved (burst) while full");

        //==================================================================
        start_test("Drain to empty (order check, exact empty)");
        //==================================================================
        // Read exactly DEPTH words one per r_clk; empty must stay 0 until
        // the last one is taken, then go 1 (no writes -> flag is exact).
        @(negedge r_clk);
        for (i = 0; i < DEPTH; i = i + 1) begin
            check(empty === 1'b0, "empty asserted too early");
            r_en = 1'b1;
            @(negedge r_clk);
        end
        r_en = 1'b0;
        check(empty === 1'b1, "empty not asserted after reading all words");
        check(sb_count == 0, "model count != 0 after drain");
        repeat (3) @(negedge r_clk);              // last r_data compared
        wait_full_is(1'b0);
        check(full === 1'b0, "full should clear after FIFO is drained");

        //==================================================================
        start_test("Underflow: reads while empty are ignored");
        //==================================================================
        rp_snap = dut.r_ptr_b;
        for (i = 0; i < 6; i = i + 1) rd_one;
        check(dut.r_ptr_b === rp_snap, "read pointer moved while empty");
        check(empty === 1'b1, "empty dropped during underflow attempts");
        @(negedge r_clk);
        r_en = 1'b1;
        repeat (5) @(negedge r_clk);
        r_en = 1'b0;
        check(dut.r_ptr_b === rp_snap, "read pointer moved (burst) while empty");

        //==================================================================
        start_test("Wrap-around: fill/drain from every pointer offset");
        //==================================================================
        // Move both pointers forward by 1 each iteration, then fill to full
        // and drain. Covers every gray-code (ptr, wrap-bit) combination.
        do_reset;
        for (k = 0; k < 2*DEPTH + 3; k = k + 1) begin
            // advance both pointers by one (write one, read one)
            wr_one($urandom);
            wait_empty_is(1'b0);
            rd_one;
            repeat (3) @(negedge r_clk);
            wait_empty_is(1'b1);
            settle;
            // fill to full
            wr_burst(DEPTH);
            check(full === 1'b1, "full not asserted (wrap sweep)");
            wr_one(8'hEE);                        // overflow attempt
            check(sb_count == DEPTH, "overflow accepted (wrap sweep)");
            // drain
            wait_empty_is(1'b0);
            drain_all;
            check(sb_count == 0, "words left after drain (wrap sweep)");
            check(empty === 1'b1, "empty not asserted (wrap sweep)");
            settle;
            check(full === 1'b0, "full stuck high (wrap sweep)");
        end

        //==================================================================
        start_test("Full -> not full -> full again");
        //==================================================================
        do_reset;
        wr_burst(DEPTH);
        check(full === 1'b1, "full expected");
        wait_empty_is(1'b0);
        rd_one;                                   // free ONE slot
        wait_full_is(1'b0);
        check(full === 1'b0, "full should deassert after one read");
        wr_one(8'h11);                            // take it again
        check(sb_count == DEPTH, "model should be full again");
        check(full === 1'b1, "full should re-assert after refill");
        wait_empty_is(1'b0);
        drain_all;
        settle;

        //==================================================================
        start_test("Empty -> not empty -> empty again");
        //==================================================================
        do_reset;
        check(empty === 1'b1, "empty expected");
        wr_one(8'h77);
        wait_empty_is(1'b0);
        check(empty === 1'b0, "empty should deassert");
        rd_one;
        repeat (3) @(negedge r_clk);
        wait_empty_is(1'b1);
        check(empty === 1'b1, "empty should re-assert");
        wr_burst(3);
        wait_empty_is(1'b0);
        drain_all;
        check(empty === 1'b1, "empty should re-assert after 3 words");

        //==================================================================
        start_test("Simultaneous read & write, equal clocks");
        //==================================================================
        do_reset;
        w_half = 5.0; r_half = 5.0;
        wr_burst(DEPTH/2);                        // pre-load half
        wait_empty_is(1'b0);
        // run writer and reader together for 300 cycles
        fork
            begin : sim_w
                integer j;
                @(negedge w_clk);
                for (j = 0; j < 300; j = j + 1) begin
                    w_en = !full; w_data = $urandom;
                    @(negedge w_clk);
                end
                w_en = 1'b0;
            end
            begin : sim_r
                integer j;
                @(negedge r_clk);
                for (j = 0; j < 300; j = j + 1) begin
                    r_en = !empty;
                    @(negedge r_clk);
                end
                r_en = 1'b0;
            end
        join
        wait_empty_is(1'b0);
        drain_all;
        settle;
        check(sb_count == 0, "scoreboard not empty after simultaneous test");

        //==================================================================
        start_test("Random: fast writer / slow reader (hits full)");
        //==================================================================
        do_reset;
        w_half = 3.0; r_half = 11.0;
        random_traffic(600, 90, 60);
        check(saw_full > 0, "full was never observed in this test");

        //==================================================================
        start_test("Random: slow writer / fast reader (hits empty)");
        //==================================================================
        do_reset;
        w_half = 13.0; r_half = 3.0;
        random_traffic(300, 40, 95);
        check(saw_empty > 0, "empty was never observed in this test");

        //==================================================================
        start_test("Random: equal clocks, odd phase offset");
        //==================================================================
        do_reset;
        w_half = 5.0; r_half = 5.0;
        #2.3;                                     // shift relative phase
        random_traffic(600, 70, 70);

        //==================================================================
        start_test("Random: near-equal clocks (drifting phase)");
        //==================================================================
        do_reset;
        w_half = 5.0; r_half = 5.13;
        random_traffic(800, 80, 80);
        w_half = 5.13; r_half = 5.0;
        random_traffic(800, 80, 80);

        //==================================================================
        start_test("Async reset in the middle of traffic");
        //==================================================================
        w_half = 5.0; r_half = 7.0;
        do_reset;
        wr_burst(DEPTH);                          // fill it
        wait_empty_is(1'b0);
        rd_burst(5);
        // asynchronous assert, not aligned to any clock edge
        #3.7;
        w_rst_n = 1'b0; r_rst_n = 1'b0;
        w_en = 1'b0;    r_en = 1'b0;
        #1;
        check(full  === 1'b0, "full not cleared by async reset");
        check(empty === 1'b1, "empty not set by async reset");
        check(dut.w_ptr_b === 0 && dut.r_ptr_b === 0, "pointers not cleared by async reset");
        repeat (3) @(negedge w_clk);
        repeat (3) @(negedge r_clk);
        sb_wr_idx = 0; sb_rd_idx = 0; rd_pending = 1'b0;
        #1;
        w_rst_n = 1'b1; r_rst_n = 1'b1;
        repeat (4) @(negedge w_clk);
        repeat (4) @(negedge r_clk);
        check(empty === 1'b1, "empty should be 1 after mid-traffic reset");
        check(full  === 1'b0, "full should be 0 after mid-traffic reset");
        // and the FIFO must still work, with NO stale data leaking out
        wr_burst(10);
        wait_empty_is(1'b0);
        drain_all;
        check(sb_count == 0, "post-reset data not fully read back");

        //==================================================================
        start_test("Reset while full, then refill");
        //==================================================================
        do_reset;
        wr_burst(DEPTH);
        check(full === 1'b1, "full expected before reset");
        do_reset;
        check(full  === 1'b0, "full should clear on reset");
        check(empty === 1'b1, "empty should be 1 on reset");
        wr_burst(DEPTH);
        check(full === 1'b1, "full should assert again after reset+refill");
        wait_empty_is(1'b0);
        drain_all;

        //==================================================================
        // Summary
        //==================================================================
        settle;
        $display("==================================================");
        $display(" Accepted writes : %0d", total_wr);
        $display(" Accepted reads  : %0d", total_rd);
        $display(" Checks run      : %0d", checks);
        $display(" Errors          : %0d", errors);
        if (errors == 0) $display(" RESULT: *** PASS ***");
        else             $display(" RESULT: *** FAIL ***");
        $display("==================================================");
        $finish;
    end

    // Global watchdog
    initial begin
        #50_000_000;
        $display("TIMEOUT: simulation hung");
        $finish;
    end

endmodule