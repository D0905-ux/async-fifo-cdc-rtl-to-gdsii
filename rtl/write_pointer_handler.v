module wptr_handler #(parameter WIDTH=5)( //parameter WIDTH = 5 is used to define the width of the write pointer 
                                         //IMPORTANT TO NOTE THAT : The pointer length is log2(fifo_depth) + 1, where fifo_depth is the depth of the FIFO. The extra bit is used to detect the wrap around condition in the FIFO. 
    input wire w_clk,w_rst_n,w_en,             //write side clock and reset (active low) and write enable signals 
    input wire [WIDTH-1:0] r_ptr_gr_sync,      //read pointer in grey code synchronized to the write clock domain
    output reg [WIDTH-1:0] w_ptr_gr, w_ptr_b,  //write pointer in grey code (w_ptr_gr) and binary write pointer (w_ptr_b)
    output reg  full                          //FIFO full flag, asserted by the write pointer handler when the FIFO is full
);

    reg [WIDTH-1:0] w_ptr_gr_next, w_ptr_b_next; //next values of the write pointer in grey code and binary
    //reg wrap_around;     Not used                        //flag to indicate that the write pointer has wrapped around in the fifo 
    wire w_full;                                  //FIFO full flag, asserted when the write pointer is equal to the read pointer in grey code with the MSB inverted

    //updating the write pointer in binary and grey code
    assign w_ptr_b_next = w_ptr_b + (w_en & ~full);          //increment the binary write pointer if write enable is asserted and FIFO is not full
    assign w_ptr_gr_next = (w_ptr_b_next >> 1) ^ w_ptr_b_next; //binary to grey code converter converter 

    //FIFO full flag logic 
    assign w_full = (w_ptr_gr_next == {~r_ptr_gr_sync[WIDTH-1:WIDTH-2], r_ptr_gr_sync[WIDTH-3:0]}); //FIFO is full when the next write pointer in grey code is equal to the read pointer in grey code with the 

// Async FIFO full condition (Cummings style):
// Pointers have WIDTH = ADDR_WIDTH + 1 bits; the extra MSB tracks wraparound phase.
// In Gray code, flipping the top two bits [WIDTH-1:WIDTH-2] while keeping [WIDTH-3:0]
// unchanged maps a pointer to the exact same physical slot on the opposite wrap phase
// (one full FIFO depth ahead, independent of where r_ptr sits).
// Comparing against w_ptr_gr_next (rather than current w_ptr_gr) asserts w_full on
// the cycle the last free slot is written, preventing an extra write on the next cycle.
// Synchronizer lag on r_ptr_gr_sync can only make w_full conservative (never early-empty/overflow).

    //updating all the pointers 
    always @(posedge w_clk, negedge w_rst_n)
    begin 
        if (!w_rst_n) //active low reset is asserted
        begin
            w_ptr_b <= 'b0; //reset the binary write pointer to 0
            w_ptr_gr <= 'b0; //reset the grey code write pointer to 0
        end
        else //reset is de-asserted
        begin
            w_ptr_b <= w_ptr_b_next; //update the binary write pointer to the next value
            w_ptr_gr <= w_ptr_gr_next; //update the grey code write pointer to the next value
        end
    end

    //updating the full flag 
    always @(posedge w_clk, negedge w_rst_n)
    begin
        if(!w_rst_n) full <= 1'b0; //reset the FIFO full flag to 0
        else         full<= w_full;//update the FIFO full flag to the next value
    end
endmodule

       