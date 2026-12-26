// FIFO Testbench - D2 deliverable (Verilator + Icarus compatible)
// Self-checking testbench for FWFT AXI-Stream FIFO RTL

`timescale 1ns/1ps
`default_nettype none

module fifo_tb;

parameter int DEPTH = 16;
parameter int DATA_WIDTH = 32;
parameter int TKEEP_WIDTH = 4;
parameter int TLAST_WIDTH = 1;
parameter int MAX_PKT_QUEUE = DEPTH * 2;

localparam int COUNT_WIDTH = $clog2(DEPTH + 1);

// Clock and reset
logic clk;
logic resetn;

// DUT interfaces
logic [DATA_WIDTH-1:0]  s_axis_tdata;
logic [TKEEP_WIDTH-1:0] s_axis_tkeep;
logic                   s_axis_tlast;
logic                   s_axis_tvalid;
wire                    s_axis_tready;

logic [DATA_WIDTH-1:0]  m_axis_tdata;
logic [TKEEP_WIDTH-1:0] m_axis_tkeep;
logic                   m_axis_tlast;
logic                   m_axis_tvalid;
logic                   m_axis_tready;

// Handshake-driven scoreboard circular buffer (no struct queues -> Icarus + Verilator)
logic [DATA_WIDTH-1:0]  exp_tdata_q [0:DEPTH-1];
logic [TKEEP_WIDTH-1:0] exp_tkeep_q [0:DEPTH-1];
logic                   exp_tlast_q [0:DEPTH-1];
int                     exp_head;
int                     exp_tail;
int                     exp_count;
logic                   sb_enable;

// Per-packet beat-length FIFO (fixed array -> Icarus + Verilator)
int                     exp_pkt_len_q [0:MAX_PKT_QUEUE-1];
int                     pkt_len_head;
int                     pkt_len_tail;
int                     pkt_len_count;
int                     sb_exp_pkt_len;

// Module-scope scoreboard temps (avoids Verilator IMPLICITSTATIC)
logic [DATA_WIDTH-1:0]  sb_exp_tdata;
logic [TKEEP_WIDTH-1:0] sb_exp_tkeep;
logic                   sb_exp_tlast;

// AXI-Stream stability checker state (Verilator + Icarus compatible)
logic                   prev_s_stall;
logic [DATA_WIDTH-1:0]  prev_s_tdata;
logic [TKEEP_WIDTH-1:0] prev_s_tkeep;
logic                   prev_s_tlast;
logic                   prev_s_tvalid;

logic                   prev_m_stall;
logic [DATA_WIDTH-1:0]  prev_m_tdata;
logic [TKEEP_WIDTH-1:0] prev_m_tkeep;
logic                   prev_m_tlast;
logic                   prev_m_tvalid;
logic                   proto_check_enable;

// Packet-boundary / framing checker state
int                     in_pkt_beats;
int                     out_pkt_beats;
int                     completed_pkts;
int                     open_pkt_count;

// Deterministic PRNG for stress stimulus (avoids simulator-specific randomize quirks)
logic [31:0]            lfsr_state;

// Test counters
int test_num;
int pass_count, fail_count;

// Clock generation (100 MHz)
initial begin
    clk = 0;
    forever #5 clk = ~clk;
end

// Optional VCD dump for Verilator --trace-vcd / EPWave
initial begin
`ifdef DUMP_VCD
    $dumpfile("dump.vcd");
    $dumpvars(0, fifo_tb);
`endif
end

// DUT instantiation
fifo #(
    .DEPTH(DEPTH),
    .DATA_WIDTH(DATA_WIDTH),
    .TKEEP_WIDTH(TKEEP_WIDTH),
    .TLAST_WIDTH(TLAST_WIDTH)
) dut (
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

task automatic sb_clear;
    exp_head       = 0;
    exp_tail       = 0;
    exp_count      = 0;
    pkt_len_head   = 0;
    pkt_len_tail   = 0;
    pkt_len_count  = 0;
    in_pkt_beats   = 0;
    out_pkt_beats  = 0;
    completed_pkts = 0;
    open_pkt_count = 0;
endtask

task automatic proto_clear;
    prev_s_stall   = 1'b0;
    prev_s_tdata   = '0;
    prev_s_tkeep   = '0;
    prev_s_tlast   = 1'b0;
    prev_s_tvalid  = 1'b0;

    prev_m_stall   = 1'b0;
    prev_m_tdata   = '0;
    prev_m_tkeep   = '0;
    prev_m_tlast   = 1'b0;
    prev_m_tvalid  = 1'b0;
endtask

function automatic logic [31:0] next_lfsr(input logic [31:0] cur);
    logic fb;
    fb = cur[31] ^ cur[21] ^ cur[1] ^ cur[0];
    next_lfsr = {cur[30:0], fb};
endfunction

// Cycle-accurate scoreboard + packet-boundary monitor (4-state X/Z reset & output safe)
always @(posedge clk) begin
    if ((resetn !== 1'b0) && (resetn !== 1'b1)) begin
        $display("FAIL [t=%0t]: resetn is 4-state unknown (%b)", $time, resetn);
        fail_count++;
    end else if (!resetn) begin
        sb_clear();
        proto_clear();
    end else begin
        if (proto_check_enable) begin
            // 4-state check on m_axis_tvalid and active payload/control
            if ((m_axis_tvalid !== 1'b0) && (m_axis_tvalid !== 1'b1)) begin
                $display("FAIL [t=%0t]: m_axis_tvalid is 4-state unknown (%b)", $time, m_axis_tvalid);
                fail_count++;
            end else if (m_axis_tvalid === 1'b1) begin
                if ((^m_axis_tdata === 1'bx) || (^m_axis_tkeep === 1'bx) ||
                    ((m_axis_tlast !== 1'b0) && (m_axis_tlast !== 1'b1))) begin
                    $display("FAIL [t=%0t]: m_axis X/Z on active beat (tdata=%h tkeep=%h tlast=%b)",
                             $time, m_axis_tdata, m_axis_tkeep, m_axis_tlast);
                    fail_count++;
                end
            end

            // Source-side AXI-Stream stability check
            if (prev_s_stall && s_axis_tvalid) begin
                if (s_axis_tvalid !== prev_s_tvalid ||
                    s_axis_tdata  !== prev_s_tdata  ||
                    s_axis_tkeep  !== prev_s_tkeep  ||
                    s_axis_tlast  !== prev_s_tlast) begin
                    $display("FAIL [t=%0t]: s_axis stability violation under backpressure | prev(v=%b d=%h k=%h l=%b) cur(v=%b d=%h k=%h l=%b rdy=%b)",
         $time, prev_s_tvalid, prev_s_tdata, prev_s_tkeep, prev_s_tlast,
         s_axis_tvalid, s_axis_tdata, s_axis_tkeep, s_axis_tlast, s_axis_tready);
                    fail_count++;
                end
            end

            // DUT-side AXI-Stream stability check
            if (prev_m_stall && m_axis_tvalid) begin
                if (m_axis_tvalid !== prev_m_tvalid ||
                    m_axis_tdata  !== prev_m_tdata  ||
                    m_axis_tkeep  !== prev_m_tkeep  ||
                    m_axis_tlast  !== prev_m_tlast) begin
                    $display("FAIL [t=%0t]: m_axis stability violation under backpressure", $time);
                    fail_count++;
                end
            end

            prev_s_stall  = (s_axis_tvalid && !s_axis_tready);
            prev_s_tdata  = s_axis_tdata;
            prev_s_tkeep  = s_axis_tkeep;
            prev_s_tlast  = s_axis_tlast;
            prev_s_tvalid = s_axis_tvalid;

            prev_m_stall  = (m_axis_tvalid && !m_axis_tready);
            prev_m_tdata  = m_axis_tdata;
            prev_m_tkeep  = m_axis_tkeep;
            prev_m_tlast  = m_axis_tlast;
            prev_m_tvalid = m_axis_tvalid;
        end

        if (sb_enable) begin
            if (s_axis_tvalid && s_axis_tready) begin
                if (exp_count >= DEPTH) begin
                    $display("FAIL [t=%0t]: Scoreboard overflow on accepted write", $time);
                    fail_count++;
                end else begin
                    exp_tdata_q[exp_tail] = s_axis_tdata;
                    exp_tkeep_q[exp_tail] = s_axis_tkeep;
                    exp_tlast_q[exp_tail] = s_axis_tlast;
                    exp_tail  = (exp_tail == DEPTH - 1) ? 0 : (exp_tail + 1);
                    exp_count = exp_count + 1;

                    in_pkt_beats++;
                    if (s_axis_tlast) begin
                        if (pkt_len_count >= MAX_PKT_QUEUE) begin
                            $display("FAIL [t=%0t]: Packet length queue overflow", $time);
                            fail_count++;
                        end else begin
                            exp_pkt_len_q[pkt_len_tail] = in_pkt_beats;
                            pkt_len_tail  = (pkt_len_tail == MAX_PKT_QUEUE - 1) ? 0 : (pkt_len_tail + 1);
                            pkt_len_count = pkt_len_count + 1;
                            open_pkt_count++;
                        end           
                        in_pkt_beats = 0;
                    end
                end
            end

            if (m_axis_tvalid && m_axis_tready) begin
                if (exp_count == 0) begin
                    $display("FAIL [t=%0t]: Unexpected m_axis transfer (scoreboard empty)", $time);
                    fail_count++;
                end else begin
                    sb_exp_tdata = exp_tdata_q[exp_head];
                    sb_exp_tkeep = exp_tkeep_q[exp_head];
                    sb_exp_tlast = exp_tlast_q[exp_head];
                    exp_head     = (exp_head == DEPTH - 1) ? 0 : (exp_head + 1);
                    exp_count    = exp_count - 1;

                    if (m_axis_tdata !== sb_exp_tdata ||
                        m_axis_tkeep !== sb_exp_tkeep ||
                        m_axis_tlast !== sb_exp_tlast) begin
                        $display("FAIL [t=%0t]: Data mismatch", $time);
                        $display("  Expected: tdata=%h tkeep=%h tlast=%b",
                                 sb_exp_tdata, sb_exp_tkeep, sb_exp_tlast);
                        $display("  Got:      tdata=%h tkeep=%h tlast=%b",
                                 m_axis_tdata, m_axis_tkeep, m_axis_tlast);
                        fail_count++;
                    end

                    out_pkt_beats++;
                    if (m_axis_tlast) begin
                        if (open_pkt_count == 0 || pkt_len_count == 0) begin
                            $display("FAIL [t=%0t]: Unexpected m_axis_tlast with no open packet", $time);
                            fail_count++;
                        end else begin
                            sb_exp_pkt_len = exp_pkt_len_q[pkt_len_head];
                            pkt_len_head   = (pkt_len_head == MAX_PKT_QUEUE - 1) ? 0 : (pkt_len_head + 1);
                            pkt_len_count  = pkt_len_count - 1;
                            if (out_pkt_beats != sb_exp_pkt_len) begin
                                $display("FAIL [t=%0t]: Packet beat-length mismatch (expected=%0d got=%0d)",
                                         $time, sb_exp_pkt_len, out_pkt_beats);
                                fail_count++;
                            end
                            open_pkt_count--;
                        end
                        completed_pkts++;
                        out_pkt_beats = 0;
                    end
                end
            end
        end
    end
end

task automatic wait_clk;
    @(posedge clk);
    @(negedge clk);
endtask

// Handshake-gated AXI-Stream beat driver (holds payload stable during backpressure)
task automatic send_beat(
    input logic [DATA_WIDTH-1:0]  data,
    input logic [TKEEP_WIDTH-1:0] keep,
    input logic                   last
);
    int guard;
    s_axis_tvalid = 1'b1;
    s_axis_tdata  = data;
    s_axis_tkeep  = keep;
    s_axis_tlast  = last;
    guard = 0;
    @(posedge clk);
    while (!(s_axis_tvalid && s_axis_tready) && guard < (DEPTH * 8 + 32)) begin
        @(posedge clk);
        guard++;
    end
    if (!(s_axis_tvalid && s_axis_tready)) begin
        $display("FAIL [t=%0t]: send_beat timeout waiting for s_axis_tready", $time);
        fail_count++;
    end
    @(negedge clk);
endtask

task automatic do_reset;
    sb_enable          = 0;
    proto_check_enable = 0;
    resetn             = 0;
    s_axis_tvalid      = 0;
    s_axis_tdata       = '0;
    s_axis_tkeep       = '0;
    s_axis_tlast       = 0;
    m_axis_tready      = 0;
    sb_clear();
    proto_clear();
    @(posedge clk);
    @(posedge clk);
    @(negedge clk);
    resetn = 1;
    wait_clk();
    sb_enable          = 1;
    proto_check_enable = 1;
endtask

task automatic check_drain_clean(input string ctx);
    if (exp_count != 0) begin
        $display("FAIL [%s]: Scoreboard not empty after drain (exp_count=%0d)", ctx, exp_count);
        fail_count++;
    end
    if (pkt_len_count != 0) begin
        $display("FAIL [%s]: Unconsumed packet length entries (pkt_len_count=%0d)", ctx, pkt_len_count);
        fail_count++;
    end
    if (in_pkt_beats != 0 || out_pkt_beats != 0 || open_pkt_count != 0) begin
        $display("FAIL [%s]: Unterminated packet framing (in_beats=%0d out_beats=%0d open_pkts=%0d)",
                 ctx, in_pkt_beats, out_pkt_beats, open_pkt_count);
        fail_count++;
    end
endtask

task automatic record_result(input string name, input int err_before);
    int delta = fail_count - err_before;
    if (delta == 0) begin
        $display("[%0t] PASS: %s", $time, name);
        pass_count++;
    end else if (delta > 0) begin
        $display("[%0t] FAIL: %s (%0d error(s))", $time, name, delta);
    end else begin
        $display("[%0t] WARN: %s (fail_count decreased: %0d -> %0d)",
                 $time, name, err_before, fail_count);
    end
endtask

// TC-001: Reset from idle
task automatic tc_001_reset;
    int err0;
    err0 = fail_count;
    test_num = 1;
    $display("\n=== TC-001: Reset from idle ===");
    do_reset();

    if (s_axis_tready !== 1'b1) begin
        $display("[%0t] ERROR TC-001: s_axis_tready=%b (expected 1'b1)", $time, s_axis_tready);
        fail_count++;
    end
    if (m_axis_tvalid !== 1'b0) begin
        $display("[%0t] ERROR TC-001: m_axis_tvalid=%b (expected 1'b0)", $time, m_axis_tvalid);
        fail_count++;
    end
    if (exp_count !== 0) begin
        $display("[%0t] ERROR TC-001: exp_count=%0d (expected 0)", $time, exp_count);
        fail_count++;
    end

    record_result("Reset state correct", err0);
endtask

// TC-002: One-beat packet
task automatic tc_002_single;
    int err0;
    err0 = fail_count;
    test_num = 2;
    $display("\n=== TC-002: One-beat packet ===");
    do_reset();

    s_axis_tvalid = 1'b1;
    s_axis_tdata  = 32'hA5A5A5A5;
    s_axis_tkeep  = 4'b1111;
    s_axis_tlast  = 1'b1;
    wait_clk();

    s_axis_tvalid = 1'b0;
    if (m_axis_tvalid !== 1'b1)
        fail_count++;
    if (m_axis_tdata !== 32'hA5A5A5A5 || m_axis_tkeep !== 4'b1111 || m_axis_tlast !== 1'b1)
        fail_count++;

    m_axis_tready = 1'b1;
    wait_clk();
    m_axis_tready = 1'b0;

    if (m_axis_tvalid !== 1'b0) fail_count++;
    check_drain_clean("TC-002");

    record_result("Single-beat packet", err0);
endtask

// TC-003: Multi-beat packet
task automatic tc_003_multi;
    int err0;
    int guard;
    err0 = fail_count;
    test_num = 3;
    $display("\n=== TC-003: Multi-beat packet ===");
    do_reset();

    // Keep consumer ready so packets larger than DEPTH (e.g., DEPTH=2) drain without deadlock
    m_axis_tready = 1'b1;
    for (int i = 0; i < 4; i++) begin
        send_beat(DATA_WIDTH'(i), 4'b1111, (i == 3));
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    guard = 0;
    while (guard < (DEPTH * 8 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    if (m_axis_tvalid !== 1'b0) fail_count++;
    check_drain_clean("TC-003");
    record_result("Multi-beat packet", err0);
endtask

// TC-004: Multiple packets
task automatic tc_004_multiple_packets;
    int err0;
    int guard;
    err0 = fail_count;
    test_num = 4;
    $display("\n=== TC-004: Multiple packets ===");
    do_reset();

    // Keep consumer ready so back-to-back packets drain cleanly at small DEPTH
    m_axis_tready = 1'b1;
    for (int i = 0; i < 3; i++) begin
        send_beat({16'h1000, 16'(i)}, 4'b1111, (i == 2));
    end
    for (int i = 0; i < 2; i++) begin
        send_beat({16'h2000, 16'(i)}, 4'b1111, (i == 1));
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    guard = 0;
    while (guard < (DEPTH * 8 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    check_drain_clean("TC-004");
    record_result("Multiple packets", err0);
endtask

// TC-005: Fill FIFO
task automatic tc_005_fill;
    int err0;
    err0 = fail_count;
    test_num = 5;
    $display("\n=== TC-005: Fill FIFO ===");
    do_reset();

    for (int i = 0; i < DEPTH; i++) begin
        send_beat(DATA_WIDTH'(i), 4'b1111, (i == DEPTH - 1));
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    // Allow scoreboard/RTL handshake updates to settle on the final edge
    wait_clk();

    if (s_axis_tready !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-005 expected s_axis_tready=0 when full, got %b",
                 $time, s_axis_tready);
        fail_count++;
    end
    if (exp_count != DEPTH) begin
        $display("FAIL [t=%0t]: TC-005 expected exp_count=%0d, got %0d",
                 $time, DEPTH, exp_count);
        fail_count++;
    end

    record_result("FIFO full signal correct", err0);
endtask

// TC-006: Drain FIFO
task automatic tc_006_drain;
    int err0;
    int guard;
    int drained;
    err0 = fail_count;
    test_num = 6;
    $display("\n=== TC-006: Drain FIFO ===");
    do_reset();

    for (int i = 0; i < DEPTH; i++) begin
        send_beat(DATA_WIDTH'(i), 4'b1111, (i == DEPTH - 1));
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    if (exp_count != DEPTH) begin
        $display("FAIL [t=%0t]: TC-006 expected exp_count=%0d after fill, got %0d",
                 $time, DEPTH, exp_count);
        fail_count++;
    end

    m_axis_tready = 1'b1;
    drained = 0;
    guard = 0;
    while (drained < DEPTH && guard < (DEPTH * 4 + 32)) begin
        @(posedge clk);
        if (m_axis_tvalid === 1'b1 && m_axis_tready === 1'b1) begin
            drained++;
        end else if (drained == 0 && guard == 0) begin
            // FWFT check: first beat should be valid immediately once ready
            $display("FAIL [t=%0t]: TC-006 expected m_axis_tvalid=1 on drain start", $time);
            fail_count++;
        end
        @(negedge clk);
        guard++;
    end
    m_axis_tready = 1'b0;

    if (drained != DEPTH) begin
        $display("FAIL [t=%0t]: TC-006 only drained %0d/%0d beats (guard timeout)",
                 $time, drained, DEPTH);
        fail_count++;
    end

    // Give 1 cycle for output handshake update before checking empty
    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-006 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-006");
    record_result("FIFO drained correctly", err0);
endtask

task automatic tc_007_read_empty;
    int err0;
    err0 = fail_count;
    test_num = 7;
    $display("\n=== TC-007: Read while empty ===");
    do_reset();

    m_axis_tready = 1'b1;
    for (int cyc = 0; cyc < 3; cyc++) begin
        wait_clk();
        if (m_axis_tvalid !== 1'b0) begin
            $display("FAIL [t=%0t]: TC-007 expected m_axis_tvalid=0 while empty, got %b",
                     $time, m_axis_tvalid);
            fail_count++;
        end
    end
    m_axis_tready = 1'b0;

    check_drain_clean("TC-007");
    record_result("No output transfer when empty", err0);
endtask

// TC-008: Write while full (holds payload stable during backpressure)
task automatic tc_008_write_full;
    int err0;
    int guard;
    err0 = fail_count;
    test_num = 8;
    $display("\n=== TC-008: Write while full ===");
    do_reset();

    for (int i = 0; i < DEPTH; i++) begin
        send_beat(DATA_WIDTH'(i), 4'b1111, (i == DEPTH - 1));
    end

    // Attempt one extra beat while full; payload stays held across the blocked cycle
    s_axis_tvalid = 1'b1;
    s_axis_tdata  = DATA_WIDTH'(DEPTH);
    s_axis_tkeep  = 4'b1111;
    s_axis_tlast  = 1'b1;

    @(posedge clk);
    if (s_axis_tready !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-008 expected s_axis_tready=0 while full, got %b",
                 $time, s_axis_tready);
        fail_count++;
    end
    @(negedge clk);

    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    if (exp_count != DEPTH) begin
        $display("FAIL [t=%0t]: TC-008 expected exp_count=%0d after blocked write, got %0d",
                 $time, DEPTH, exp_count);
        fail_count++;
    end

    m_axis_tready = 1'b1;
    guard = 0;
    while (guard < (DEPTH * 4 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    check_drain_clean("TC-008");
    record_result("Write while full blocked correctly", err0);
endtask

// TC-009: Simultaneous read/write
task automatic tc_009_simultaneous;
    int err0;
    int guard;
    int sim_handshakes;
    err0 = fail_count;
    test_num = 9;
    $display("\n=== TC-009: Simultaneous read/write ===");
    do_reset();

    if (DEPTH > 1) begin
        for (int i = 0; i < DEPTH - 1; i++) begin
            send_beat(DATA_WIDTH'(i), 4'b1111, (i == DEPTH - 2));
        end
        s_axis_tvalid = 1'b0;
        s_axis_tlast  = 1'b0;
    end

    // Drive CAFEBABE right as consumer opens up so input/output overlap
    m_axis_tready = 1'b1;
    s_axis_tvalid = 1'b1;
    s_axis_tdata  = 32'hCAFEBABE;
    s_axis_tkeep  = 4'b1111;
    s_axis_tlast  = 1'b1;

    sim_handshakes = 0;
    guard = 0;
    while (!(s_axis_tvalid && s_axis_tready) && guard < (DEPTH * 8 + 32)) begin
        @(posedge clk);
        if ((s_axis_tvalid && s_axis_tready) && (m_axis_tvalid && m_axis_tready)) begin
            sim_handshakes++;
        end
        guard++;
    end
    if (!(s_axis_tvalid && s_axis_tready)) begin
        $display("FAIL [t=%0t]: TC-009 timeout waiting for s_axis_tready on CAFEBABE", $time);
        fail_count++;
    end
    @(negedge clk);

    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    guard = 0;
    while (guard < (DEPTH * 8 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        @(posedge clk);
        if ((s_axis_tvalid && s_axis_tready) && (m_axis_tvalid && m_axis_tready)) begin
            sim_handshakes++;
        end
        @(negedge clk);
        guard++;
    end
    m_axis_tready = 1'b0;

    if (sim_handshakes == 0 && DEPTH > 1) begin
        $display("WARN [t=%0t]: TC-009 saw 0 same-cycle read/write handshakes", $time);
    end

    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-009 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-009");
    record_result("Simultaneous read/write correct", err0);
endtask

// TC-010: Output stalled
task automatic tc_010_output_stall;
    int err0;
    logic [DATA_WIDTH-1:0] held_data;
    logic [TKEEP_WIDTH-1:0] held_keep;
    logic held_last;
    err0 = fail_count;
    test_num = 10;
    $display("\n=== TC-010: Output stalled ===");
    do_reset();

    send_beat(32'hA5A5A5A5, 4'b1111, 1'b1);
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    if (m_axis_tvalid !== 1'b1) begin
        $display("FAIL [t=%0t]: TC-010 expected m_axis_tvalid=1 after write, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    held_data = m_axis_tdata;
    held_keep = m_axis_tkeep;
    held_last = m_axis_tlast;

    repeat (2) begin
        wait_clk();
        if (m_axis_tvalid !== 1'b1) begin
            $display("FAIL [t=%0t]: TC-010 m_axis_tvalid dropped during stall (%b)",
                     $time, m_axis_tvalid);
            fail_count++;
        end
        if (m_axis_tdata !== held_data || m_axis_tkeep !== held_keep || m_axis_tlast !== held_last) begin
            $display("FAIL [t=%0t]: TC-010 output changed during stall (data=%h/%h keep=%b/%b last=%b/%b)",
                     $time, m_axis_tdata, held_data, m_axis_tkeep, held_keep, m_axis_tlast, held_last);
            fail_count++;
        end
    end

    m_axis_tready = 1'b1;
    wait_clk();
    m_axis_tready = 1'b0;

    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-010 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-010");
    record_result("Output stalls correct", err0);
endtask

// TC-011: Partial TKEEP
task automatic tc_011_partial_tkeep;
    int err0;
    int guard;
    err0 = fail_count;
    test_num = 11;
    $display("\n=== TC-011: Partial TKEEP ===");
    do_reset();

    // Non-contiguous byte-enable mask (4'b1010) on a single-beat packet
    send_beat(32'hDEADBEEF, 4'b1010, 1'b1);
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    // FWFT check: output should present the beat before m_axis_tready is asserted
    if (m_axis_tvalid !== 1'b1) begin
        $display("FAIL [t=%0t]: TC-011 expected m_axis_tvalid=1 after write, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end
    if (m_axis_tdata !== 32'hDEADBEEF || m_axis_tkeep !== 4'b1010 || m_axis_tlast !== 1'b1) begin
        $display("FAIL [t=%0t]: TC-011 mismatch (data=%h/%h keep=%b/%b last=%b/%b)",
                 $time, m_axis_tdata, 32'hDEADBEEF, m_axis_tkeep, 4'b1010, m_axis_tlast, 1'b1);
        fail_count++;
    end

    m_axis_tready = 1'b1;
    guard = 0;
    while (guard < 16 && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-011 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-011");
    record_result("Partial TKEEP preserved", err0);
endtask

// TC-012: Wraparound and occupancy
task automatic tc_012_wraparound;
    int err0;
    int accepted;
    int guard;
    err0 = fail_count;
    test_num = 12;
    $display("\n=== TC-012: Wraparound and occupancy ===");
    do_reset();

    // Pass 1: fill to DEPTH with backpressure-stable stimulus
    accepted = 0;
    for (int cycle = 0; (cycle < DEPTH * 2 + 16) && (accepted < DEPTH); cycle++) begin
        if (!(s_axis_tvalid && !s_axis_tready)) begin
            s_axis_tvalid = 1'b1;
            s_axis_tdata  = DATA_WIDTH'(accepted);
            s_axis_tkeep  = 4'b1111;
            s_axis_tlast  = (accepted == DEPTH - 1);
        end
        @(posedge clk);
        if (s_axis_tvalid && s_axis_tready)
            accepted++;
        @(negedge clk);
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    if (accepted != DEPTH) begin
        $display("FAIL [t=%0t]: TC-012 pass 1 only accepted %0d/%0d beats",
                 $time, accepted, DEPTH);
        fail_count++;
    end

    // Drain pass 1
    m_axis_tready = 1'b1;
    guard = 0;
    while (guard < (DEPTH * 4 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    // Pass 2: refill with offset tags to force pointer wraparound in circular RTL
    accepted = 0;
    for (int cycle = 0; (cycle < DEPTH * 2 + 16) && (accepted < DEPTH); cycle++) begin
        if (!(s_axis_tvalid && !s_axis_tready)) begin
            s_axis_tvalid = 1'b1;
            s_axis_tdata  = {16'h0001, 16'(accepted)};
            s_axis_tkeep  = 4'b1111;
            s_axis_tlast  = (accepted == DEPTH - 1);
        end
        @(posedge clk);
        if (s_axis_tvalid && s_axis_tready)
            accepted++;
        @(negedge clk);
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    if (accepted != DEPTH) begin
        $display("FAIL [t=%0t]: TC-012 pass 2 only accepted %0d/%0d beats",
                 $time, accepted, DEPTH);
        fail_count++;
    end

    // Drain pass 2
    m_axis_tready = 1'b1;
    guard = 0;
    while (guard < (DEPTH * 4 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-012 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-012");
    record_result("Wraparound and occupancy correct", err0);
endtask

// TC-013: Mid-packet reset pulse & post-reset framing check
task automatic tc_013_mid_packet_reset;
    int err0;
    int guard;
    err0 = fail_count;
    test_num = 13;
    $display("\n=== TC-013: Mid-packet reset pulse ===");
    do_reset();

    // Start a packet and abort mid-frame (tlast stays 0)
    for (int i = 0; i < 2; i++) begin
        send_beat(32'hBAD0_0000 + DATA_WIDTH'(i), 4'b1111, 1'b0);
    end

    // Suppress scoreboard/protocol checks across the deliberate reset flush
    sb_enable          = 1'b0;
    proto_check_enable = 1'b0;
    s_axis_tvalid      = 1'b0;
    s_axis_tlast       = 1'b0;
    m_axis_tready      = 1'b0;

    resetn = 1'b0;
    sb_clear();
    proto_clear();
    repeat (2) wait_clk();
    resetn = 1'b1;
    wait_clk();

    sb_enable          = 1'b1;
    proto_check_enable = 1'b1;

    if (m_axis_tvalid !== 1'b0 || exp_count != 0) begin
        $display("FAIL [t=%0t]: TC-013 post-reset not clean (m_valid=%b, exp_count=%0d)",
                 $time, m_axis_tvalid, exp_count);
        fail_count++;
    end

    // Send a clean 2-beat packet after reset to verify framing resynchronization
    for (int i = 0; i < 2; i++) begin
        send_beat(32'h600D_0000 + DATA_WIDTH'(i), 4'b1111, (i == 1));
    end
    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;

    m_axis_tready = 1'b1;
    guard = 0;
    while (guard < 16 && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        guard++;
    end
    m_axis_tready = 1'b0;

    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-013 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-013");
    record_result("Mid-packet reset clears framing", err0);
endtask

// TC-014: Weighted random backpressure & simultaneous R/W stress
task automatic tc_014_random_stress;
    int err0;
    int pkt_rem;
    int beat_idx;
    int flush_guard;
    bit hold_beat;
    err0 = fail_count;
    test_num = 22;
    $display("\n=== TC-014: Random backpressure stress ===");
    do_reset();

    lfsr_state = 32'h1ACE_B00C;
    pkt_rem    = 1 + 32'(lfsr_state[2:0]);
    beat_idx   = 0;
    hold_beat  = 1'b0;

    for (int cyc = 0; cyc < 200; cyc++) begin
        lfsr_state = next_lfsr(lfsr_state);

        if (!hold_beat) begin
            if (lfsr_state[1:0] != 2'b00) begin
                s_axis_tvalid = 1'b1;
                s_axis_tdata  = {16'(cyc), 16'(beat_idx)};
                s_axis_tkeep  = (lfsr_state[5:4] == 2'b00) ? 4'b1010 : 4'b1111;
                s_axis_tlast  = (pkt_rem <= 1);
            end else begin
                s_axis_tvalid = 1'b0;
                s_axis_tlast  = 1'b0;
            end
        end

        m_axis_tready = (lfsr_state[8:7] != 2'b00);
        @(posedge clk);

        if (s_axis_tvalid && s_axis_tready) begin
            hold_beat = 1'b0;
            if (s_axis_tlast) begin
                lfsr_state = next_lfsr(lfsr_state);
                pkt_rem    = 1 + (32'(lfsr_state[3:0]) % 6);
                beat_idx   = 0;
            end else begin
                pkt_rem--;
                beat_idx++;
            end
        end else if (s_axis_tvalid && !s_axis_tready) begin
            hold_beat = 1'b1;
        end else begin
            hold_beat = 1'b0;
        end

        @(negedge clk);
    end

    if (in_pkt_beats != 0) begin
        m_axis_tready = 1'b1;

        // Phase 1: let any currently held non-last beat handshake
        if (hold_beat && (s_axis_tlast !== 1'b1)) begin
            s_axis_tvalid = 1'b1;
            flush_guard   = 0;
            while (flush_guard < (DEPTH * 8 + 32) && hold_beat) begin
                @(posedge clk);
                if (s_axis_tvalid && s_axis_tready)
                    hold_beat = 1'b0;
                @(negedge clk);
                flush_guard++;
            end
        end

        // Phase 2: terminate the open packet
        if (in_pkt_beats != 0) begin
            s_axis_tvalid = 1'b1;
            s_axis_tdata  = 32'hDEAD_F00D;
            s_axis_tkeep  = 4'b1111;
            s_axis_tlast  = 1'b1;
            flush_guard   = 0;
            while (flush_guard < (DEPTH * 8 + 32) && in_pkt_beats != 0) begin
                @(posedge clk);
                @(negedge clk);
                flush_guard++;
            end
        end

        if (in_pkt_beats != 0) begin
            $display("FAIL [t=%0t]: TC-022 flush timeout (rdy=%b m_valid=%b last=%b in_beats=%0d exp_count=%0d)",
                     $time, s_axis_tready, m_axis_tvalid, s_axis_tlast, in_pkt_beats, exp_count);
            fail_count++;
        end
    end

    s_axis_tvalid = 1'b0;
    s_axis_tlast  = 1'b0;
    hold_beat     = 1'b0;
    m_axis_tready = 1'b1;

    flush_guard = 0;
    while (flush_guard < (DEPTH * 8 + 32) && (exp_count > 0 || m_axis_tvalid === 1'b1)) begin
        wait_clk();
        flush_guard++;
    end
    m_axis_tready = 1'b0;

    wait_clk();
    if (m_axis_tvalid !== 1'b0) begin
        $display("FAIL [t=%0t]: TC-022 expected m_axis_tvalid=0 after drain, got %b",
                 $time, m_axis_tvalid);
        fail_count++;
    end

    check_drain_clean("TC-014");
    record_result("Random backpressure stress", err0);
endtask

task automatic print_summary;
    $display("\n==================================");
    $display("Test Summary: %0d passed, %0d failed", pass_count, fail_count);
    $display("==================================");
    if ((pass_count + fail_count) > 0 && fail_count == 0)
        $display("D2 Acceptance Criteria: PASSED");
    else
        $display("D2 Acceptance Criteria: FAILED");
endtask

initial begin
    pass_count         = 0;
    fail_count         = 0;
    sb_enable          = 0;
    proto_check_enable = 0;
    lfsr_state         = 32'h1ACE_B00C;
    sb_clear();
    proto_clear();

    $display("==================================");
    $display("FIFO Testbench");
    $display("==================================");
    $display("Parameters: DEPTH=%0d, DATA_WIDTH=%0d", DEPTH, DATA_WIDTH);

    tc_001_reset();
    tc_002_single();
    tc_003_multi();
    tc_004_multiple_packets();
    tc_005_fill();
    tc_006_drain();
    tc_007_read_empty();
    tc_008_write_full();
    tc_009_simultaneous();
    tc_010_output_stall();
    tc_011_partial_tkeep();
    tc_012_wraparound();
    tc_013_mid_packet_reset();
    tc_014_random_stress();

    print_summary();
    $finish(0);
end

endmodule

`default_nettype wire