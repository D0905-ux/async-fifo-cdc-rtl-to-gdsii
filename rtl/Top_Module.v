//include the necessary files
`include "2_ff_synchronizer.v"
`include "fifo_memory.v"
`include "read_pointer_handler.v"
`include "write_pointer_handler.v"

module async_fifo #(parameter DEPTH=32, DATA_WIDTH=8)(     //parameter DEPTH = 32 is used to define the depth of the FIFO, parameter DATA_WIDTH = 8 is used to define the width of the data
    input wire w_clk, w_rst_n, w_en,                       //write clock, reset (active low) and write enable signals
    input wire r_clk, r_rst_n, r_en,                       //read clock, reset (active low) and read enable signals
    input wire [DATA_WIDTH-1:0] w_data,                    //data to be written into the FIFO
    output reg [DATA_WIDTH-1:0] r_data,                    //data to be read from the FIFO
    output reg full, empty                                 //FIFO full and empty flags
    );

    parameter  PTR_WIDTH = $clog2(DEPTH) + 1; //parameter PTR_WIDTH is used to define the width of the pointers which is log2(fifo_depth) + 1, where fifo_depth is the depth of the FIFO. The extra bit is used to detect the wrap around condition in the FIFO.

    //declaring the write and read pointers in grey code and binary
    reg [PTR_WIDTH-1:0] w_ptr_gr, w_ptr_b, r_ptr_gr, r_ptr_b;  //write and read pointers in grey code and binary
    //declaring the write and read pointers in grey code synchronized to the opposite clock domain
    wire [PTR_WIDTH-1:0] w_ptr_gr_sync, r_ptr_gr_sync; //write and read pointers in grey code synchronized to the opposite clock domain

    // Synchronize read pointer (gray) into the write clock domain
    two_ff_synchronizer #(.WIDTH(PTR_WIDTH)) sync_r2w (
        .clk      (w_clk),
        .rst_n    (w_rst_n),
        .async_in (r_ptr_gr),
        .sync_out (r_ptr_gr_sync)
    );

    // Synchronize write pointer (gray) into the read clock domain
    two_ff_synchronizer #(.WIDTH(PTR_WIDTH)) sync_w2r (
        .clk      (r_clk),
        .rst_n    (r_rst_n),
        .async_in (w_ptr_gr),
        .sync_out (w_ptr_gr_sync)
    );

    // Write pointer handler (generates full)
    wptr_handler #(.WIDTH(PTR_WIDTH)) wptr_h (
        .w_clk         (w_clk),
        .w_rst_n       (w_rst_n),
        .w_en          (w_en),
        .r_ptr_gr_sync (r_ptr_gr_sync),
        .w_ptr_gr      (w_ptr_gr),
        .w_ptr_b       (w_ptr_b),
        .full          (full)
    );
 
    // Read pointer handler (generates empty)
    rptr_handler #(.WIDTH(PTR_WIDTH)) rptr_h (
        .r_clk         (r_clk),
        .r_rst_n       (r_rst_n),
        .r_en          (r_en),
        .w_ptr_gr_sync (w_ptr_gr_sync),
        .r_ptr_gr      (r_ptr_gr),
        .r_ptr_b       (r_ptr_b),
        .empty         (empty)
    );
 
    // Dual-clock memory
    fifo_mem #(
        .DEPTH      (DEPTH),
        .DATA_WIDTH (DATA_WIDTH),
        .PTR_WIDTH  (PTR_WIDTH)
    ) mem (
        .w_clk  (w_clk),
        .w_en   (w_en),
        .r_clk  (r_clk),
        .r_en   (r_en),
        .w_data (w_data),
        .w_ptr_b(w_ptr_b),
        .r_ptr_b(r_ptr_b),
        .full   (full),
        .empty  (empty),
        .r_data (r_data)
    );
 
endmodule