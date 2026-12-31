`timescale 1ns/1ps
`default_nettype none

module axis_datapath_tb;

parameter int DEPTH = 16;
localparam int DATA_WIDTH = 32;
localparam int TKEEP_WIDTH = 4;

logic clk = 1'b0;
logic resetn;
logic [DATA_WIDTH-1:0] s_axis_tdata;
logic [TKEEP_WIDTH-1:0] s_axis_tkeep;
logic s_axis_tlast;
logic s_axis_tvalid;
wire s_axis_tready;
wire [DATA_WIDTH-1:0] m_axis_tdata;
wire [TKEEP_WIDTH-1:0] m_axis_tkeep;
wire m_axis_tlast;
wire m_axis_tvalid;
logic m_axis_tready;

logic [DATA_WIDTH-1:0] expected_data [0:DEPTH-1];
logic [TKEEP_WIDTH-1:0] expected_keep [0:DEPTH-1];
logic expected_last [0:DEPTH-1];
int head, tail, queued, errors;
logic prev_output_stall;
logic [DATA_WIDTH+TKEEP_WIDTH:0] prev_output;

axis_packet_buffer #(.DEPTH(DEPTH)) dut (.*);

always #5 clk = ~clk;

// Score only interface handshakes; never inspect the FIFO's implementation state.
always @(posedge clk) begin
    if (!resetn) begin
        head = 0;
        tail = 0;
        queued = 0;
        prev_output_stall = 1'b0;
    end else begin
        if (prev_output_stall &&
            (!m_axis_tvalid || {m_axis_tdata, m_axis_tkeep, m_axis_tlast} !== prev_output)) begin
            $error("output changed or valid dropped while stalled");
            errors++;
        end
        prev_output_stall = m_axis_tvalid && !m_axis_tready;
        prev_output = {m_axis_tdata, m_axis_tkeep, m_axis_tlast};

        if (s_axis_tvalid && s_axis_tready) begin
            if (queued == DEPTH) begin
                $error("reference queue overflow on accepted input");
                errors++;
            end else begin
                expected_data[tail] = s_axis_tdata;
                expected_keep[tail] = s_axis_tkeep;
                expected_last[tail] = s_axis_tlast;
                tail = (tail == DEPTH - 1) ? 0 : tail + 1;
                queued++;
            end
        end

        if (m_axis_tvalid && m_axis_tready) begin
            if (queued == 0) begin
                $error("unexpected output handshake with empty reference queue");
                errors++;
            end else begin
                if ({m_axis_tdata, m_axis_tkeep, m_axis_tlast} !==
                    {expected_data[head], expected_keep[head], expected_last[head]}) begin
                    $error("datapath mismatch at expected queue entry %0d", head);
                    errors++;
                end
                head = (head == DEPTH - 1) ? 0 : head + 1;
                queued--;
            end
        end
    end
end

task automatic tick;
    @(posedge clk);
    #1;
endtask

task automatic send_beat(
    input logic [DATA_WIDTH-1:0] data,
    input logic [TKEEP_WIDTH-1:0] keep,
    input logic last
);
    int guard;
    @(negedge clk);
    s_axis_tdata = data;
    s_axis_tkeep = keep;
    s_axis_tlast = last;
    s_axis_tvalid = 1'b1;
    guard = 0;
    do begin
        @(posedge clk);
        guard++;
        if (guard > DEPTH * 4 + 16) $fatal(1, "input beat timed out waiting for ready");
    end while (!s_axis_tready);
    @(negedge clk);
    s_axis_tvalid = 1'b0;
endtask

task automatic drain;
    int guard;
    @(negedge clk);
    m_axis_tready = 1'b1;
    guard = 0;
    while (queued != 0 && guard < DEPTH * 4 + 16) begin
        tick();
        guard++;
    end
    if (queued != 0) $fatal(1, "drain timed out with %0d expected beats", queued);
    @(negedge clk);
    m_axis_tready = 1'b0;
    tick();
    if (m_axis_tvalid) $fatal(1, "output valid remained asserted after drain");
endtask

task automatic reset_dut;
    @(negedge clk);
    resetn = 1'b0;
    s_axis_tvalid = 1'b0;
    s_axis_tdata = '0;
    s_axis_tkeep = '0;
    s_axis_tlast = 1'b0;
    m_axis_tready = 1'b0;
    repeat (2) tick();
    @(negedge clk);
    resetn = 1'b1;
    tick();
    if (!s_axis_tready || m_axis_tvalid) $fatal(1, "FIFO reset state incorrect");
endtask

logic [31:0] lfsr;
logic holding;
logic [DATA_WIDTH-1:0] random_data;
logic [TKEEP_WIDTH-1:0] random_keep;
logic random_last;
logic random_valid;
logic random_ready;

initial begin
    if (DEPTH < 1) $fatal(1, "DEPTH must be >= 1");
    errors = 0;
    resetn = 1'b1;
    s_axis_tvalid = 1'b0;
    s_axis_tdata = '0;
    s_axis_tkeep = '0;
    s_axis_tlast = 1'b0;
    m_axis_tready = 1'b0;
    reset_dut();

    // Empty push is accepted, but the FIFO's pre-edge empty policy prevents a same-cycle pop.
    @(negedge clk);
    s_axis_tvalid = 1'b1;
    s_axis_tdata = 32'hE001_0001;
    s_axis_tkeep = 4'b1010;
    s_axis_tlast = 1'b1;
    m_axis_tready = 1'b1;
    if (!s_axis_tready || m_axis_tvalid)
        $fatal(1, "empty boundary setup incorrect");
    @(posedge clk);
    #1;
    if (!m_axis_tvalid)
        $fatal(1, "empty push/pop boundary differs from D2 FIFO policy");
    @(negedge clk);
    s_axis_tvalid = 1'b0;
    m_axis_tready = 1'b0;
    drain();

    // Stall a complete packet at the output and verify all sidebands survive.
    send_beat(32'hA5A5_0001, 4'b1111, 1'b0);
    send_beat(32'hA5A5_0002, 4'b0101, 1'b1);
    repeat (3) tick();
    if (!m_axis_tvalid || m_axis_tdata !== 32'hA5A5_0001 ||
        m_axis_tkeep !== 4'b1111 || m_axis_tlast !== 1'b0)
        $fatal(1, "stalled output did not retain first packet beat");
    drain();

    // Fill to full, then offer another beat as a pop occurs. D2 does not accept
    // that write on the full-at-start cycle; it remains valid and is accepted next.
    for (int i = 0; i < DEPTH; i++)
        send_beat(32'hF000_0000 | DATA_WIDTH'(i), 4'(i), (i == DEPTH - 1));
    if (s_axis_tready) $fatal(1, "input ready asserted while FIFO is full");
    @(negedge clk);
    s_axis_tvalid = 1'b1;
    s_axis_tdata = 32'hFACE_CAFE;
    s_axis_tkeep = 4'b0011;
    s_axis_tlast = 1'b1;
    m_axis_tready = 1'b1;
    if (s_axis_tready || !m_axis_tvalid)
        $fatal(1, "full boundary setup incorrect");
    @(posedge clk);
    #1;
    @(negedge clk);
    if (!s_axis_tready) $fatal(1, "FIFO did not become ready after pop");
    @(posedge clk);
    @(negedge clk);
    m_axis_tready = 1'b1;
    if (holding) begin
        int flush_guard;
        flush_guard = 0;
        while (holding && flush_guard < DEPTH * 4 + 16) begin
            @(posedge clk);
            if (s_axis_tvalid && s_axis_tready) holding = 1'b0;
            @(negedge clk);
            flush_guard++;
        end
        if (holding) $fatal(1, "random traffic source could not complete held beat");
    end
    s_axis_tvalid = 1'b0;
    drain();

    // Deterministic mixed traffic/backpressure; source holds each offered beat
    // unchanged until the shared FIFO ready signal accepts it.
    lfsr = 32'h1ACE_B00C;
    holding = 1'b0;
    random_data = '0;
    random_keep = '0;
    random_last = 1'b0;
    random_valid = 1'b0;
    random_ready = 1'b0;
    for (int cycle = 0; cycle < 300; cycle++) begin
        @(negedge clk);
        lfsr = {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
        random_ready = lfsr[8:7] != 2'b00;
        m_axis_tready = random_ready;
        if (!holding) begin
            random_valid = lfsr[1:0] != 2'b00;
            if (random_valid) begin
                random_data = {16'(cycle), 16'(lfsr[31:16])};
                random_keep = lfsr[5:2];
                random_last = lfsr[6];
            end
        end
        s_axis_tvalid = random_valid;
        s_axis_tdata = random_data;
        s_axis_tkeep = random_keep;
        s_axis_tlast = random_last;
        @(posedge clk);
        if (s_axis_tvalid && s_axis_tready) begin
            holding = 1'b0;
            random_valid = 1'b0;
        end else if (s_axis_tvalid) begin
            holding = 1'b1;
        end
    end
    @(negedge clk);
    s_axis_tvalid = 1'b0;
    drain();

    if (queued != 0) $fatal(1, "reference queue not empty at test completion");
    if (errors != 0) $fatal(1, "datapath test failed with %0d error(s)", errors);
    $display("D3 AXI datapath PASS (DEPTH=%0d)", DEPTH);
    $finish;
end

endmodule

`default_nettype wire
