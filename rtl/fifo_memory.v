module fifo_mem #(parameter DEPTH=32 ,DATA_WIDTH=8, PTR_WIDTH=6)( //parameter DEPTH = 32 is used to define the depth of the FIFO, parameter DATA_WIDTH = 8 is used to define the width of the data and parameter PTR_WIDTH = 6 is used to define the width of the pointers
    input wire w_clk, w_en, r_clk, r_en,                          //write and read clock and enable signals . We donot give the fifo the reset signals as those only need to work on the pointer handlers and the synchronizers, not the actual memory 
    input wire [DATA_WIDTH-1:0] w_data,                           //data to be written into the FIFO
    input wire [PTR_WIDTH-1:0] w_ptr_b, r_ptr_b,                  //binary write and read pointer, No need to give the grey code pointers as they are only used in the pointer handlers and synchronizers.
    input wire full, empty,                                       //FIFO full and empty flags
    output reg [DATA_WIDTH-1:0] r_data                            //data to be read from the FIFO
    );

   //declaring the FIFO memory array 
   reg [DATA_WIDTH-1:0] fifo_mem [0:DEPTH-1]; //FIFO memory arrays of DATA_WIDTH width bits each and DEPTH number of entries

    //write operation
    always @(posedge w_clk) begin
        if (w_en & ~full) begin                                  //write data into the FIFO memory array if write enable is asserted and FIFO is not full
            fifo_mem[w_ptr_b[PTR_WIDTH-2:0]] <= w_data;          //Slice [PTR_WIDTH-2:0] drops the extra MSB wraparound bit so that we only look at the index of the fifo memory array. The extra MSB bit is used to detect the wrap around condition in the FIFO and is not used for indexing the FIFO memory array.
        end
    end

    // Read operation
    always @(posedge r_clk) begin
        if (r_en & ~empty) begin                                 //read data from the FIFO memory array if read enable is asserted and FIFO is not empty
            r_data <= fifo_mem[r_ptr_b[PTR_WIDTH-2:0]];          // physical slot indexed by the lower PTR_WIDTH-1 bits of the binary read pointer.
        end
    end
endmodule
