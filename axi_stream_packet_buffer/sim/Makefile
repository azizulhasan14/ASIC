# Makefile for FIFO D2 deliverable
# Verilator-based simulation

# Verilator settings
VERILATOR = verilator
VERILATOR_OPTS = --trace --timing --top-module fifo_tb --threads 2 --binary

# Project root and files
PROJECT_ROOT = /root/ASIC/axi_stream_packet_buffer
DUT = $(PROJECT_ROOT)/rtl/fifo.sv
TB = $(PROJECT_ROOT)/tb/fifo_tb.sv
BIN = $(PROJECT_ROOT)/sim/Vfifo_tb

.PHONY: all sim clean

all: sim

# Full build: compile and run
sim: $(BIN)
	@echo "=== Running simulation ==="
	@$(BIN)
	@echo "=== Simulation done ==="

$(BIN): $(DUT) $(TB)
	@echo "=== Compiling with Verilator ==="
	@rm -rf $(PROJECT_ROOT)/obj_dir
	@cd $(PROJECT_ROOT) && $(VERILATOR) $(VERILATOR_OPTS) -I./rtl ./rtl/fifo.sv ./tb/fifo_tb.sv -o $@

# Clean build artifacts
clean:
	rm -f $(BIN)
	rm -rf $(PROJECT_ROOT)/obj_dir

# Debug build with more info
debug:
	$(VERILATOR) --trace --timing --top-module fifo_tb --threads 2 --binary \
		-I $(PROJECT_ROOT)/rtl \
		$(DUT) $(TB) \
		-o $(BIN)_debug