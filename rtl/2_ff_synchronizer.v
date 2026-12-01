module two_ff_synchronizer #(parameter WIDTH = 5)( //parameter WIDTH = 5 is used to define the width of the pointers which are to be synchronized to the clock domain
    input wire clk , rst_n,                      //clock and reset (active low) signals)
    input wire [WIDTH-1:0] async_in,                         //asynchronous input signal
    output reg [WIDTH-1:0] sync_out                         //synchronized output signal
);

    reg [WIDTH-1:0] q1;                                    //first flip_flop output

    always @(posedge clk, negedge rst_n)       
    begin
        if (!rst_n)                            //acive low reset is asserted 
        begin
            q1       <= 'b0;                  //we define it as 'b0 as it can be used for any width of the pointer and it will be automatically adjusted to the width of the pointer
            sync_out <= 'b0;
        end
        else                                   //reset is de-asserted
        begin
            q1        <= async_in ;             //first flip_flop captures the asynchronous input
            sync_out  <= q1;                   //as a non-blocking assignment is asserted, there are 2 seperate flip_flops which make the output synchronized to the clock domain
        end
    end
endmodule
