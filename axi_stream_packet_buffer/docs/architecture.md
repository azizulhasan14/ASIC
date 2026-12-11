# Architecture

## 1. Project overview

Design and verify a configurable packet-buffer IP that accepts data over an AXI4-Stream input interface, temporarily stores the data in a FIFO-based buffer, and forwards it through an AXI4-Stream output interface. An APB3 slave interface provides software-visible configuration and status registers.

The project will include:

- A parameterized synchronous FIFO.
- AXI4-Stream input and output datapaths.
- Packet-boundary tracking using `TLAST`.
- Byte-valid information using `TKEEP`.
- Backpressure handling through `TVALID` and `TREADY`.
- APB3 control and status registers.
- Programmable FIFO threshold and interrupt status.
- A SystemVerilog verification environment.
- An independent reference model and transaction scoreboard.
- SystemVerilog Assertions (SVA).
- Constrained-random stimulus and functional coverage.
- A UVM environment built in stages.
- Python-based regression automation and reporting.
- Reproducible build instructions, documentation, and CI.

## 2. Top-level block diagram

```text
                    +---------------------------------------+
                    |       APB3 Control Interface           |
                    |  PADDR/PSEL/PENABLE/PWRITE/PWDATA     |
                    |  PRDATA/PREADY/PSLVERR                |
                    +-------------------+-------------------+
                                        |
                                        v
+-------------------+       +-----------+-----------+       +-------------------+
| AXI4-Stream Input |       |       Packet Buffer   |       | AXI4-Stream Output|
|                   |       |                       |       |                   |
| TDATA             +------>| Input Handshake       |       |                   |
| TKEEP             |       |       |               |       |                   |
| TLAST             |       |       v               |       |                   |
| TVALID            |       | +-------------------+ |       | TDATA             |
| TREADY             |<------+ | FIFO Storage      | +------>| TKEEP             |
|                   |       | | Data + TKEEP      | |       | TLAST             |
+-------------------+       | | + TLAST           | |       | TVALID            |
                            | +-------------------+ |       | TREADY             |
                            |       ^       |       |       +-------------------+
                            |       |       v       |
                            | +-------------------+ |
                            | | Pointer / Count   | |
                            | | Full / Empty      | |
                            | +-------------------+ |
                            |       |               |
                            | +-------------------+ |
                            | | Packet / Status   | |
                            | | Threshold / IRQ   | |
                            | +-------------------+ |
                            +-----------+-----------+
                                        |
                                        v
                                  Interrupt Output
```

## 3. Major blocks

### A. FIFO storage

Stores one accepted AXI4-Stream beat per entry.

Each entry contains:

- `TDATA`: 32-bit payload.
- `TKEEP`: 4-bit byte qualifier.
- `TLAST`: 1-bit end-of-packet marker.

The storage width is therefore 37 bits for the initial configuration.

### B. Input handshake logic

An input transfer is accepted only when:

```systemverilog
s_axis_tvalid && s_axis_tready
```

The accepted payload and sideband fields are written into the FIFO together.

### C. Output handshake logic

An output transfer occurs only when:

```systemverilog
m_axis_tvalid && m_axis_tready
```

The output entry must remain stable if `m_axis_tvalid` is asserted and `m_axis_tready` is deasserted.

### D. FIFO control

Tracks:

- Write pointer.
- Read pointer.
- Occupancy.
- Full condition.
- Empty condition.
- Simultaneous push/pop behavior.

### E. APB register block

Provides software-visible access to configuration and status.

### F. Packet and interrupt status

Tracks accepted and transmitted packet boundaries and generates the defined interrupt status.
