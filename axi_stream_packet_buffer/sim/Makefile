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
AXIS_DUT = $(PROJECT_ROOT)/rtl/axis_packet_buffer.sv
AXIS_TB = $(PROJECT_ROOT)/tb/axis_datapath_tb.sv
AXIS_BIN = $(PROJECT_ROOT)/sim/Vaxis_datapath_tb
AXIS_OBJ_DIR = $(PROJECT_ROOT)/obj_dir_axis

.PHONY: all sim axis_sim clean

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

# Week 3 datapath test uses its own build directory, leaving the D2 flow intact.
axis_sim: $(AXIS_BIN)
	@echo "=== Running AXI datapath simulation ==="
	@$(AXIS_BIN)

$(AXIS_BIN): $(DUT) $(AXIS_DUT) $(AXIS_TB)
	@echo "=== Compiling AXI datapath with Verilator ==="
	@cd $(PROJECT_ROOT) && $(VERILATOR) --trace --timing --top-module axis_datapath_tb --threads 2 --binary \
		--Mdir $(AXIS_OBJ_DIR) -I./rtl ./rtl/fifo.sv ./rtl/axis_packet_buffer.sv ./tb/axis_datapath_tb.sv -o $@

# Clean build artifacts
clean:
	rm -f $(BIN) $(AXIS_BIN)
	rm -rf $(PROJECT_ROOT)/obj_dir $(AXIS_OBJ_DIR)

# Debug build with more info
debug:
	$(VERILATOR) --trace --timing --top-module fifo_tb --threads 2 --binary \
		-I $(PROJECT_ROOT)/rtl \
		$(DUT) $(TB) \
		-o $(BIN)_debug
