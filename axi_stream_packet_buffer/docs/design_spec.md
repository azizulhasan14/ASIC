# Design Specification

APB-controlled AXI4-Stream packet buffer IP.

## 1. Scope and design baseline

This section establishes the initial design assumptions. Any change to these assumptions should be recorded in the revision history and reflected in the RTL, verification plan, and tests.

### 1.1 Initial configuration

| Parameter                 | Initial value                  | Notes                          |
|---------------------------|--------------------------------|--------------------------------|
| AXI4-Stream data width    | 32 bits                        | Four byte lanes                |
| FIFO depth                | 16 entries                     | Parameterizable                |
| FIFO pointer width        | 4 bits                         | For 16 entries, with wrap handling |
| FIFO occupancy width      | 5 bits                         | Must represent values 0 through 16 |
| Clock domains             | 1                              | Input, output, and APB share one clock |
| Reset                     | Active-low, synchronous        | Reset sampled on rising clock edge |
| Streaming protocol        | AXI4-Stream                    | Single input and single output |
| Control protocol          | APB3                           | Single APB slave               |
| Packet boundary           | `TLAST`                        | Stored with each data beat     |
| Byte qualifier            | `TKEEP`                        | Stored with each data beat     |
| Error response            | APB `PSLVERR`                  | For defined invalid accesses   |
| Interrupt                 | Level status output            | Derived from enabled status conditions |

**Important reset clarification:** The project baseline uses a synchronous, active-low reset named `resetn`. This means reset is asserted low and sampled on the active clock edge. Do not implement an asynchronous reset unless the specification is deliberately revised.

### 1.2 Functional scope

The IP shall:

- Accept AXI4-Stream input transfers when the input handshake succeeds.
- Store accepted data, `TKEEP`, and `TLAST`.
- Present stored entries on the output interface in their original order.
- Retain output payload and sideband information while the receiver applies backpressure.
- Prevent writes when the FIFO cannot accept data.
- Prevent reads when no data is available.
- Track FIFO occupancy.
- Track accepted packet boundaries.
- Expose status and configuration through APB3 registers.
- Support programmable almost-full threshold.
- Provide interrupt status and interrupt enable behavior.
- Recover from reset according to the specified reset behavior.

### 1.3 Explicitly out of scope for the first version

The first version will not include:

- Multiple clock domains or asynchronous FIFOs.
- AXI4 memory-mapped transactions.
- DMA engines.
- Multiple input or output streams.
- Packet routing or arbitration.
- Packet dropping policies beyond the defined full/backpressure behavior.
- ECC or parity protection.
- Physical design, synthesis optimization, timing closure, or silicon characterization.
- A production-grade interrupt controller.
- A complete operating-system driver.

These may be future extensions, but should not distract from completing and verifying the core IP.

## 2. FIFO microarchitecture

### 2.1 FIFO organization

Initial configuration:

- Depth: 16 entries.
- Entry width: 37 bits.
- Write pointer: 4 bits.
- Read pointer: 4 bits.
- Occupancy: 5 bits.

The pointer width is `PTR_WIDTH = ceil(log2(DEPTH))`. The occupancy width must represent values from zero through the FIFO depth: `COUNT_WIDTH = ceil(log2(DEPTH+1))`. For depth 16: pointer width = 4, occupancy width = 5.

### 2.2 Circular pointer behavior

The read and write pointers wrap around at the configured FIFO depth. For a power-of-two depth, a 4-bit pointer naturally wraps from 15 to 0. For a future parameterized implementation that permits non-power-of-two depths, explicit wrap logic is required.

### 2.3 Occupancy behavior

Let:

- `push` = accepted input write.
- `pop` = accepted output read.

| Push | Pop | Occupancy update |
|------|-----|------------------|
| 0    | 0   | Hold             |
| 1    | 0   | Increment        |
| 0    | 1   | Decrement        |
| 1    | 1   | Hold             |

**Initial policy:** A write is accepted only when the FIFO is not full at the beginning of the cycle. A simultaneous pop from a full FIFO does not make that same-cycle input write acceptable. This conservative policy simplifies the initial control logic and must be reflected in the input ready behavior and tests.

Likewise, a pop is accepted only when the FIFO is not empty at the beginning of the cycle. A simultaneous push into an empty FIFO does not make the new entry available for same-cycle output transfer.

These are deliberate initial microarchitectural choices, not universal FIFO requirements.

### 2.4 Full and empty conditions

```systemverilog
assign empty = (occupancy == 0);
assign full  = (occupancy == DEPTH);
```

Input ready is initially:

```systemverilog
assign s_axis_tready = !full;
```

Output valid is initially:

```systemverilog
assign m_axis_tvalid = !empty;
```

The implementation must ensure that the output payload is meaningful whenever output valid is asserted.

### 2.5 Almost-full threshold

A programmable threshold register determines when almost-full status becomes active.

Initial behavior:

```systemverilog
almost_full = (occupancy >= almost_full_threshold);
```

The threshold reset value should be documented. The threshold's legal range is 1 through FIFO depth. Invalid programmed values should either be rejected or clamped according to a documented policy. The first implementation should use a clearly defined policy and test it.

### 2.6 Packet tracking

A packet is a sequence of accepted input beats ending with an accepted beat whose `TLAST` is high.

- Increment the input packet counter when an input handshake accepts `TLAST=1`.
- Increment the output packet counter when an output handshake accepts `TLAST=1`.
- Packet count in the buffer is the number of complete packet boundaries accepted but not yet transmitted, subject to the chosen counter-width and wrap policy.

For the first version, packet counters should be wide enough for practical simulation and their wrap behavior must be specified. Do not assume that a packet counter is identical to the number of packets currently stored if partial packets are in flight.

The first version is a streaming FIFO with packet-boundary tracking. It is **not** a store-and-forward packet buffer: it may begin outputting a packet before the final beat of that packet has arrived.

### 2.7 TKEEP behavior

`TKEEP[i]` indicates whether byte lane `i` of `TDATA` is valid.

The DUT shall preserve `TKEEP` exactly from input to output.

The first version should preserve all `TKEEP` patterns. If the project later chooses to reject illegal patterns for a particular application, that behavior must be explicitly added to the specification.

## 3. Functional requirements

Each requirement has a unique identifier so that it can be linked to RTL, tests, assertions, and coverage.

| ID      | Requirement                                                        | Verification evidence        |
|---------|--------------------------------------------------------------------|------------------------------|
| FR-001  | DUT shall reset all documented state when synchronous active-low reset is sampled | Reset test, assertions |
| FR-002  | DUT shall accept input data only on input handshake                | Input monitor and scoreboard |
| FR-003  | DUT shall preserve accepted data ordering                          | End-to-end scoreboard        |
| FR-004  | DUT shall preserve TKEEP                                           | Scoreboard                   |
| FR-005  | DUT shall preserve TLAST                                           | Scoreboard and packet tests  |
| FR-006  | DUT shall not accept a new beat while FIFO is full under the initial policy | Full-boundary test  |
| FR-007  | DUT shall not output a beat while FIFO is empty                    | Empty test and assertion     |
| FR-008  | DUT shall retain output payload while stalled                      | SVA and backpressure test    |
| FR-009  | DUT shall update occupancy correctly for push-only, pop-only, both, and neither | Scoreboard and coverage |
| FR-010  | DUT shall expose correct FIFO status through APB                   | APB readback tests           |
| FR-011  | DUT shall support programmable almost-full threshold               | Register and boundary tests  |
| FR-012  | DUT shall generate the configured interrupt status                 | Interrupt tests              |
| FR-013  | DUT shall preserve packet ordering and boundaries                  | Packet scoreboard            |
| FR-014  | DUT shall implement documented APB read/write behavior             | APB protocol tests           |
| FR-015  | DUT shall return documented behavior for invalid addresses         | APB error tests              |
| FR-016  | DUT shall recover from reset during traffic                        | Reset-under-traffic test     |

Requirements may be refined as implementation details become clearer. Changes must be reflected in the traceability matrix.
