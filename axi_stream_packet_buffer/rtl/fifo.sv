// FIFO RTL - D2 deliverable
// Parameterized synchronous FIFO with separate data storage and occupancy tracking
// Follows the microarchitecture specified in design_spec.md

`timescale 1ns/1ps
`default_nettype none

module fifo #(
    parameter int DEPTH = 16,
    parameter int DATA_WIDTH = 32,
    parameter int TKEEP_WIDTH = 4,
    parameter int TLAST_WIDTH = 1
)(
    input  logic                  clk,
    input  logic                  resetn,

    // Write interface (input side)
    input  logic [DATA_WIDTH-1:0] s_axis_tdata,
    input  logic [TKEEP_WIDTH-1:0] s_axis_tkeep,
    input  logic                  s_axis_tlast,
    input  logic                  s_axis_tvalid,
    output logic                  s_axis_tready,

    // Read interface (output side)
    output logic [DATA_WIDTH-1:0] m_axis_tdata,
    output logic [TKEEP_WIDTH-1:0] m_axis_tkeep,
    output logic                  m_axis_tlast,
    output logic                  m_axis_tvalid,
    input  logic                  m_axis_tready
);

localparam int ENTRY_WIDTH = DATA_WIDTH + TKEEP_WIDTH + TLAST_WIDTH;
localparam int PTR_WIDTH   = (DEPTH <= 1) ? 1 : $clog2(DEPTH);
localparam int COUNT_WIDTH = $clog2(DEPTH + 1);

initial begin
    if (DEPTH < 1) begin
        $fatal(1, "fifo: DEPTH must be >= 1, got %0d", DEPTH);
    end
    if (TLAST_WIDTH != 1) begin
        $fatal(1, "fifo: TLAST_WIDTH must be 1 for scalar s_axis_tlast, got %0d", TLAST_WIDTH);
    end
end

// Memory entry format: {tlast, tkeep, tdata}
logic [ENTRY_WIDTH-1:0] mem [0:DEPTH-1];

// Pointers and occupancy (registered)
logic [PTR_WIDTH-1:0]   wptr_reg, rptr_reg;
logic [COUNT_WIDTH-1:0] occ_reg;

// Internal full/empty flags (combinatorial based on registered occupancy)
wire full_int  = (occ_reg == COUNT_WIDTH'(DEPTH));
wire empty_int = (occ_reg == '0);

// Write and read handshake signals - resolved at clock edge
wire wr_en = s_axis_tvalid && s_axis_tready && !full_int;
wire rd_en = m_axis_tready && !empty_int;

// Next read pointer (handles non-power-of-two depths and DEPTH == 1)
wire [PTR_WIDTH-1:0] rptr_next =
    (DEPTH == 1) ? '0 :
    (rptr_reg == PTR_WIDTH'(DEPTH - 1)) ? '0 : (rptr_reg + 1'b1);

wire [ENTRY_WIDTH-1:0] wr_entry = {s_axis_tlast, s_axis_tkeep, s_axis_tdata};

// Output data register
logic [ENTRY_WIDTH-1:0] data_out_reg;

always_ff @(posedge clk) begin
    if (!resetn) begin
        wptr_reg     <= '0;
        rptr_reg     <= '0;
        occ_reg      <= '0;
        data_out_reg <= '0;
    end else begin
        // Output data register update (FWFT)
        if (rd_en) begin
            if (occ_reg == COUNT_WIDTH'(1)) begin
                if (wr_en) begin
                    data_out_reg <= wr_entry;
                end
            end else begin
                data_out_reg <= mem[rptr_next];
            end
        end else if (wr_en && empty_int) begin
            data_out_reg <= wr_entry;
        end

        // Memory write and write pointer update
        if (wr_en) begin
            mem[wptr_reg] <= wr_entry;
            wptr_reg <= (DEPTH == 1) ? '0 :
                        (wptr_reg == PTR_WIDTH'(DEPTH - 1)) ? '0 : (wptr_reg + 1'b1);
        end

        // Read pointer update
        if (rd_en) begin
            rptr_reg <= rptr_next;
        end

        // Occupancy update
        case ({wr_en, rd_en})
            2'b10:   occ_reg <= occ_reg + 1'b1; // Push only
            2'b01:   occ_reg <= occ_reg - 1'b1; // Pop only
            default: ;                          // Simultaneous push/pop or idle: hold
        endcase
    end
end

// Drive AXI-Stream output interface from FWFT register
assign m_axis_tdata  = data_out_reg[DATA_WIDTH-1:0];
assign m_axis_tkeep  = data_out_reg[DATA_WIDTH+TKEEP_WIDTH-1:DATA_WIDTH];
assign m_axis_tlast  = data_out_reg[DATA_WIDTH+TKEEP_WIDTH];
assign m_axis_tvalid = (occ_reg != '0);
assign s_axis_tready = !full_int;

`ifdef FIFO_DEBUG
    wire [PTR_WIDTH-1:0]   wptr      = wptr_reg;
    wire [PTR_WIDTH-1:0]   rptr      = rptr_reg;
    wire [COUNT_WIDTH-1:0] occupancy = occ_reg;
`endif

endmodule

`default_nettype wire