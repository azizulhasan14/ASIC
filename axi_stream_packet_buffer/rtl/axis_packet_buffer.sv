// D3 AXI4-Stream datapath: retain the D2 FIFO as the sole handshake owner.
`timescale 1ns/1ps
`default_nettype none

module axis_packet_buffer #(
    parameter int DEPTH = 16,
    parameter int DATA_WIDTH = 32,
    parameter int TKEEP_WIDTH = 4,
    parameter int TLAST_WIDTH = 1
)(
    input  logic                   clk,
    input  logic                   resetn,

    input  logic [DATA_WIDTH-1:0]  s_axis_tdata,
    input  logic [TKEEP_WIDTH-1:0] s_axis_tkeep,
    input  logic                   s_axis_tlast,
    input  logic                   s_axis_tvalid,
    output logic                   s_axis_tready,

    output logic [DATA_WIDTH-1:0]  m_axis_tdata,
    output logic [TKEEP_WIDTH-1:0] m_axis_tkeep,
    output logic                   m_axis_tlast,
    output logic                   m_axis_tvalid,
    input  logic                   m_axis_tready
);

fifo #(
    .DEPTH(DEPTH),
    .DATA_WIDTH(DATA_WIDTH),
    .TKEEP_WIDTH(TKEEP_WIDTH),
    .TLAST_WIDTH(TLAST_WIDTH)
) storage (
    .clk(clk),
    .resetn(resetn),
    .s_axis_tdata(s_axis_tdata),
    .s_axis_tkeep(s_axis_tkeep),
    .s_axis_tlast(s_axis_tlast),
    .s_axis_tvalid(s_axis_tvalid),
    .s_axis_tready(s_axis_tready),
    .m_axis_tdata(m_axis_tdata),
    .m_axis_tkeep(m_axis_tkeep),
    .m_axis_tlast(m_axis_tlast),
    .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tready(m_axis_tready)
);

endmodule

`default_nettype wire
