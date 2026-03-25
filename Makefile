fifo_run_test: clean 
	qverilog -vopt +acc uart_fifo.v uart_fifo_tb.v
	vsim work.tb -voptargs=+acc

tx_run_test: clean
	qverilog -vopt +acc uart_fifo.v tx.v tx_tb.v
	vsim work.uart_tx_tb -voptargs=+acc
	
rx_run_test: clean
	qverilog -vopt +acc uart_fifo.v rx.v rx_tb.v
	vsim work.uart_rx_tb -voptargs=+acc

uart_16550_run_test: clean
	qverilog -vopt +acc uart_fifo.v tx.v rx.v uart_register_file.v uart_16550.v uart_16550_tb.v
	vsim work.uart_16550_tb -voptargs=+acc

cmp: clean
	vcs -full64 -sverilog -debug_access+all -P $(FSDB_PATH)/novas.tab $(FSDB_PATH)/pli.a uart_fifo.v tx.v rx.v uart_register_file.v uart_16550.v uart_16550_tb.v -l vcs_compile.log
	
vcs_uart_16550_run_test: cmp	
	./simv +fsdbfile+wave.fsdb -l vcs_sim.log

clean: 
	rm -rf simv simv.daidir csrc ucli.key dump.fsdb wave.fsdb wave.vcd qverilog.log work vsim.wlf transcript verdiLog dump.vcd novas.conf novas.rc
	clear

#view_wave:
#	vsim work.tb -voptargs=+acc
