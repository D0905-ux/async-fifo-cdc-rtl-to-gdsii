.PHONY: sim sim-quick wave clean

# Full self-checking regression (16 tests, ~35k checks)
sim:
	mkdir -p sim
	iverilog -g2012 -I rtl -o sim/async_fifo_tb.out rtl/Top_Module.v tb/async_fifo_tb.v
	vvp sim/async_fifo_tb.out

# 7 small readable cases
sim-quick:
	mkdir -p sim
	iverilog -g2012 -I rtl -o sim/simple_tb.out rtl/Top_Module.v tb/simple_fifo_tb.v
	vvp sim/simple_tb.out

clean:
	rm -rf sim *.vcd
