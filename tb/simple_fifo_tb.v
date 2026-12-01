`timescale 1ns/1ps
//==========================================================================
// Simple testbench for async_fifo  (put in Async_Fifo/tb/)
//
// Run from Async_Fifo/sim/ :
//   iverilog -g2012 -I ../rtl -o simple_tb.vvp ../rtl/Top_Module.v ../tb/simple_fifo_tb.v
//   vvp simple_tb.vvp
//   gtkwave simple_tb.vcd
//
// 7 small cases, each prints PASS / FAIL:
//   1. Reset          : empty=1, full=0
//   2. One write/read : data comes back correctly
//   3. Fill the FIFO  : full goes high after DEPTH writes
//   4. Overflow       : extra writes while full are ignored
//   5. Drain the FIFO : data comes out in order, empty goes high
//   6. Underflow      : extra reads while empty are ignored
//   7. Read + write at the same time
//==========================================================================
module simple_fifo_tb();

    parameter DATA_WIDTH = 8;
    parameter DEPTH      = 8;             // small so waveforms are easy to read

    reg  [DATA_WIDTH-1:0] w_data;
    wire [DATA_WIDTH-1:0] r_data;
    wire full, empty;
    reg  w_en, r_en, w_clk, r_clk, w_rst_n, r_rst_n;

    async_fifo #(.DEPTH(DEPTH), .DATA_WIDTH(DATA_WIDTH)) dut (
        .w_clk(w_clk),   .w_rst_n(w_rst_n), .w_en(w_en), .w_data(w_data),
        .r_clk(r_clk),   .r_rst_n(r_rst_n), .r_en(r_en), .r_data(r_data),
        .full(full),     .empty(empty)
    );

    // Two different clocks (write 100 MHz, read ~71 MHz)
    always #5 w_clk = ~w_clk;
    always #7 r_clk = ~r_clk;

    //----------------------------------------------------------------------
    // Tiny scoreboard: remember what we wrote, compare with what we read
    //----------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] expected [0:255];
    integer wr_count = 0;      // words accepted by the FIFO
    integer rd_count = 0;      // words read out of the FIFO
    integer errors   = 0;
    integer i, j;              // i for the writer, j for the reader (they run in parallel in case 7)

    // Write ONE word (takes 2 write-clock cycles). Skips recording if full.
    task write_word;
        input [DATA_WIDTH-1:0] d;
        begin
            @(negedge w_clk);
            w_en   = 1;
            w_data = d;
            if (!full) begin               // FIFO will accept it
                expected[wr_count] = d;
                wr_count = wr_count + 1;
            end
            @(negedge w_clk);
            w_en = 0;
        end
    endtask

    // Read ONE word (takes 2 read-clock cycles). r_data appears 1 clock later.
    task read_word;
        begin
            @(negedge r_clk);
            r_en = 1;
            if (!empty) begin              // FIFO will give us a word
                @(negedge r_clk);
                r_en = 0;
                if (r_data !== expected[rd_count]) begin
                    $display("   MISMATCH: read %h, expected %h", r_data, expected[rd_count]);
                    errors = errors + 1;
                end else
                    $display("   read %h (ok)", r_data);
                rd_count = rd_count + 1;
            end else begin                 // empty: read is ignored
                @(negedge r_clk);
                r_en = 0;
            end
        end
    endtask

    // Print PASS/FAIL for one check
    task check;
        input        ok;
        input [8*64-1:0] what;
        begin
            if (ok) $display("   PASS: %0s", what);
            else begin
                $display("   FAIL: %0s", what);
                errors = errors + 1;
            end
        end
    endtask

    //----------------------------------------------------------------------
    // Test sequence
    //----------------------------------------------------------------------
    initial begin
        $dumpfile("simple_tb.vcd");
        $dumpvars(0, simple_fifo_tb);

        w_clk = 0;  r_clk = 0;
        w_en  = 0;  r_en  = 0;  w_data = 0;
        w_rst_n = 1; r_rst_n = 1;

        //------------------------------------------------------------------
        $display("\nCASE 1: Reset");
        //------------------------------------------------------------------
        #20 w_rst_n = 0; r_rst_n = 0;
        #40 w_rst_n = 1; r_rst_n = 1;
        repeat (4) @(posedge r_clk);
        check(empty == 1, "empty = 1 after reset");
        check(full  == 0, "full  = 0 after reset");

        //------------------------------------------------------------------
        $display("\nCASE 2: Write one word, read it back");
        //------------------------------------------------------------------
        write_word(8'hA5);
        repeat (5) @(posedge r_clk);            // wait for pointer to cross clock domains
        check(empty == 0, "empty goes low after a write");
        read_word;
        repeat (5) @(posedge r_clk);
        check(empty == 1, "empty goes high after reading it");

        //------------------------------------------------------------------
        $display("\nCASE 3: Fill the FIFO (%0d words)", DEPTH);
        //------------------------------------------------------------------
        for (i = 0; i < DEPTH; i = i + 1) begin
            check(full == 0, "full still low before last write");
            write_word(8'h10 + i);
        end
        check(full == 1, "full goes high after DEPTH writes");

        //------------------------------------------------------------------
        $display("\nCASE 4: Overflow - try 3 more writes while full");
        //------------------------------------------------------------------
        write_word(8'hEE);
        write_word(8'hEF);
        write_word(8'hF0);
        check(full == 1,          "full stays high");
        check(wr_count == DEPTH + 1, "extra writes were NOT accepted (count = 1 + DEPTH)");
        // (+1 because case 2 wrote one word earlier)

        //------------------------------------------------------------------
        $display("\nCASE 5: Drain the FIFO - data must come out in order");
        //------------------------------------------------------------------
        for (i = 0; i < DEPTH; i = i + 1)
            read_word;
        repeat (5) @(posedge r_clk);
        check(empty == 1, "empty goes high after reading everything");
        repeat (5) @(posedge w_clk);
        check(full  == 0, "full goes low once data is read");

        //------------------------------------------------------------------
        $display("\nCASE 6: Underflow - try 3 reads while empty");
        //------------------------------------------------------------------
        read_word;
        read_word;
        read_word;
        check(empty == 1, "empty stays high");
        check(rd_count == wr_count, "extra reads did NOT consume anything");

        //------------------------------------------------------------------
        $display("\nCASE 7: Read and write at the same time");
        //------------------------------------------------------------------
        for (i = 0; i < 4; i = i + 1) write_word(8'h40 + i);   // pre-load 4 words
        repeat (5) @(posedge r_clk);
        fork
            begin for (i = 0; i < 4; i = i + 1) write_word(8'h80 + i); end  // write 4 new
            begin for (j = 0; j < 4; j = j + 1) read_word;             end  // read 4 old
        join
        repeat (5) @(posedge r_clk);
        for (i = 0; i < 4; i = i + 1) read_word;               // read the other 4
        repeat (5) @(posedge r_clk);
        check(empty == 1, "empty after all words read");
        check(rd_count == wr_count, "every word written was read exactly once");

        //------------------------------------------------------------------
        $display("\n==============================");
        if (errors == 0) $display(" ALL CASES PASSED");
        else             $display(" %0d ERROR(S) - see FAIL / MISMATCH above", errors);
        $display("==============================");
        $finish;
    end

    // Safety net
    initial begin #200000; $display("TIMEOUT"); $finish; end

endmodule