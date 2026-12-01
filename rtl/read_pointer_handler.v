module rptr_handler #(parameter WIDTH=5)( //parameter WIDTH = 5 is used to define the width of the read pointer 
                                         //IMPORTANT TO NOTE THAT : The pointer length is log2(fifo_depth) + 1, where fifo_depth is the depth of the FIFO. The extra bit is used to detect the wrap around condition in the FIFO. 
    input wire               r_clk,r_rst_n,r_en,   //read side clock ,reset (acive low) and read enable signals 
    input wire [WIDTH-1:0]   w_ptr_gr_sync,        //write pointer in grey code synchronized to the read clock domain
    output reg [WIDTH-1:0]   r_ptr_gr, r_ptr_b,    //read pointer in grey code (r_ptr_gr) and binary read pointer (r_ptr_b)
    output reg  empty                              //FIFO empty flag, asserted by the read pointer handler when the FIFO is empty
    );
    //declaring the next values of the read pointer in grey code and binary and also the FIFO empty flag
    reg [WIDTH-1:0] r_ptr_gr_next, r_ptr_b_next;
    reg r_empty;                                  //FIFO empty flag, asserted when the read pointer is equal to the write pointer in grey code

    //updating the read pointer in binary and grey codes and also the FIFIO empty flag
    assign r_ptr_b_next =   r_ptr_b + (r_en & ~empty);        //increment the binary read pointer if read enable is asserted and FIFO is not empty (use empty and not r_empty because r_empty is updated in the next clock cycle)
    assign r_ptr_gr_next = (r_ptr_b_next >> 1) ^ r_ptr_b_next; //binary to grey code converter converter
    assign r_empty       =  (r_ptr_gr_next == w_ptr_gr_sync);     //FIFO is empty when the next read pointer in grey code is equal to the write pointer in grey code

    //updating all the pointers
    always @(posedge r_clk, negedge r_rst_n)
    begin
        if (!r_rst_n) //active low reset is asserted
        begin
            r_ptr_b <= 'b0; //reset the binary read pointer to 0
            r_ptr_gr <= 'b0; //reset the grey code read pointer to 0
        end
        else //reset is de-asserted
        begin
            r_ptr_b <= r_ptr_b_next; //update the binary read pointer to the next value
            r_ptr_gr <= r_ptr_gr_next; //update the grey code read pointer to the next value
        end
    end     

    //updating the empty flag   
    always @(posedge r_clk, negedge r_rst_n)
    begin
        if(!r_rst_n) empty <= 1'b1; //reset the FIFO empty flag to 1
        else         empty <= r_empty; //update the FIFO empty flag to the next value
    end
endmodule

