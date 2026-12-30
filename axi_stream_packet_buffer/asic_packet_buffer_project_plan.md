# APB-Controlled AXI4-Stream Packet Buffer IP

## Design, RTL Implementation, and Functional Verification Project

**Project type:** ASIC RTL design and functional verification portfolio
project\
**Primary target role:** ASIC Design Verification Engineer\
**Secondary skills demonstrated:** RTL design, protocol-level
verification, Python automation, regression management\
**Primary languages:** SystemVerilog, Python\
**Primary methodology:** Self-checking simulation, assertion-based
verification, constrained-random verification, coverage-driven
verification, and UVM\
**Development environment:** Ubuntu on WSL2\
**Initial simulation tools:** Verilator, GTKWave, Make, Python, Git\
**Repository status:** D1 (spec/ADR), D2 (FIFO RTL), and D3 (AXI4-Stream datapath) complete; D4+ planned

------------------------------------------------------------------------

# 1. Project Overview

## 1.1 Executive summary

Design and verify a configurable packet-buffer IP that accepts data over
an AXI4-Stream input interface, temporarily stores the data in a
FIFO-based buffer, and forwards it through an AXI4-Stream output
interface. An APB3 slave interface provides software-visible
configuration and status registers.

The project will include:

-   A parameterized synchronous FIFO.
-   AXI4-Stream input and output datapaths.
-   Packet-boundary tracking using `TLAST`.
-   Byte-valid information using `TKEEP`.
-   Backpressure handling through `TVALID` and `TREADY`.
-   APB3 control and status registers.
-   Programmable FIFO threshold and interrupt status.
-   A SystemVerilog verification environment.
-   An independent reference model and transaction scoreboard.
-   SystemVerilog Assertions (SVA).
-   Constrained-random stimulus and functional coverage.
-   A UVM environment built in stages.
-   Python-based regression automation and reporting.
-   Reproducible build instructions, documentation, and CI.

The project is deliberately structured as a sequence of engineering
deliverables. Each deliverable produces a reviewable artifact and
introduces the concepts needed for the next stage.

## 1.2 Why this project?

A standalone FIFO is a useful first RTL project, but a complete
packet-buffer subsystem demonstrates a wider range of skills relevant to
ASIC design verification:

  -----------------------------------------------------------------------
  Competency                          Evidence in this project
  ----------------------------------- -----------------------------------
  Digital design fundamentals         FIFO, pointers, counters, reset,
                                      state

  SystemVerilog RTL                   Modules, packages, parameters,
                                      procedural blocks

  Protocol understanding              APB3 and AXI4-Stream

  Testbench architecture              Interfaces, drivers, monitors,
                                      transactions

  Reference modeling                  Independent expected-data model

  Scoreboarding                       End-to-end transaction comparison

  Assertions                          Protocol and internal consistency
                                      properties

  Constrained-random verification     Random traffic, stalls, resets,
                                      register operations

  Functional coverage                 Occupancy, packet length,
                                      backpressure, boundary conditions

  UVM                                 Agents, sequences, sequencers,
                                      monitors, TLM, environment

  Python automation                   Regression runner, seed management,
                                      result parsing

  Debugging                           Waveforms, failure triage, bug
                                      reports

  Engineering practices               Specification, traceability, Git,
                                      CI, documentation
  -----------------------------------------------------------------------

The purpose is not to claim that this small IP is equivalent to a
commercial production block. The purpose is to demonstrate disciplined
engineering practices and practical verification ability.

## 1.3 Target outcome

At completion, the repository should allow another engineer to:

1.  Understand the IP's purpose and interfaces.
2.  Read the functional specification and register map.
3.  Build and simulate the RTL.
4.  Run directed and randomized tests.
5.  Inspect assertions and functional coverage.
6.  Reproduce a failure using its random seed.
7.  Review documented bugs and their fixes.
8.  Understand the limitations and future improvements.

------------------------------------------------------------------------

# 2. Scope and Design Baseline

This section establishes the initial design assumptions. Any change to
these assumptions should be recorded in the revision history and
reflected in the RTL, verification plan, and tests.

## 2.1 Initial configuration

  ------------------------------------------------------------------------
  Parameter                            Initial value Notes
  --------------------- ---------------------------- ---------------------
  AXI4-Stream data                           32 bits Four byte lanes
  width                                              

  FIFO depth                              16 entries Parameterizable

  FIFO pointer width                          4 bits For 16 entries, with
                                                     wrap handling

  FIFO occupancy width                        5 bits Must represent values
                                                     0 through 16

  Clock domains                                    1 Input, output, and
                                                     APB share one clock

  Reset                      Active-low, synchronous Reset sampled on
                                                     rising clock edge

  Streaming protocol                     AXI4-Stream Single input and
                                                     single output

  Control protocol                              APB3 Single APB slave

  Packet boundary                            `TLAST` Stored with each data
                                                     beat

  Byte qualifier                             `TKEEP` Stored with each data
                                                     beat

  Error response                       APB `PSLVERR` For defined invalid
                                                     accesses

  Interrupt                      Level status output Derived from enabled
                                                     status conditions
  ------------------------------------------------------------------------

**Important reset clarification:** The project baseline uses a
synchronous, active-low reset named `resetn`. This means reset is
asserted low and sampled on the active clock edge. Do not implement an
asynchronous reset unless the specification is deliberately revised.

## 2.2 Functional scope

The IP shall:

-   Accept AXI4-Stream input transfers when the input handshake
    succeeds.
-   Store accepted data, `TKEEP`, and `TLAST`.
-   Present stored entries on the output interface in their original
    order.
-   Retain output payload and sideband information while the receiver
    applies backpressure.
-   Prevent writes when the FIFO cannot accept data.
-   Prevent reads when no data is available.
-   Track FIFO occupancy.
-   Track accepted packet boundaries.
-   Expose status and configuration through APB3 registers.
-   Support programmable almost-full threshold.
-   Provide interrupt status and interrupt enable behavior.
-   Recover from reset according to the specified reset behavior.

## 2.3 Explicitly out of scope for the first version

The first version will not include:

-   Multiple clock domains or asynchronous FIFOs.
-   AXI4 memory-mapped transactions.
-   DMA engines.
-   Multiple input or output streams.
-   Packet routing or arbitration.
-   Packet dropping policies beyond the defined full/backpressure
    behavior.
-   ECC or parity protection.
-   Physical design, synthesis optimization, timing closure, or silicon
    characterization.
-   A production-grade interrupt controller.
-   A complete operating-system driver.

These may be future extensions, but should not distract from completing
and verifying the core IP.

------------------------------------------------------------------------

# 3. Architecture

## 3.1 Top-level block diagram

``` text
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

## 3.2 Major blocks

### A. FIFO storage

Stores one accepted AXI4-Stream beat per entry.

Each entry contains:

-   `TDATA`: 32-bit payload.
-   `TKEEP`: 4-bit byte qualifier.
-   `TLAST`: 1-bit end-of-packet marker.

The storage width is therefore 37 bits for the initial configuration.

### B. Input handshake logic

An input transfer is accepted only when:

``` systemverilog
s_axis_tvalid && s_axis_tready
```

The accepted payload and sideband fields are written into the FIFO
together.

### C. Output handshake logic

An output transfer occurs only when:

``` systemverilog
m_axis_tvalid && m_axis_tready
```

The output entry must remain stable if `m_axis_tvalid` is asserted and
`m_axis_tready` is deasserted.

### D. FIFO control

Tracks:

-   Write pointer.
-   Read pointer.
-   Occupancy.
-   Full condition.
-   Empty condition.
-   Simultaneous push/pop behavior.

### E. APB register block

Provides software-visible access to configuration and status.

### F. Packet and interrupt status

Tracks accepted and transmitted packet boundaries and generates the
defined interrupt status.

------------------------------------------------------------------------

# 4. Interface Specification

## 4.1 Clock and reset

  Signal     Direction     Width Description
  ---------- ----------- ------- ------------------------------
  `clk`      Input             1 Shared rising-edge clock
  `resetn`   Input             1 Synchronous active-low reset

All sequential state updates on `posedge clk`.

When `resetn == 0` at a rising clock edge:

-   FIFO occupancy becomes zero.
-   Read and write pointers become zero.
-   FIFO status is empty.
-   Packet counters return to their specified reset values.
-   Configuration registers return to reset defaults.
-   Interrupt status is cleared.
-   Output valid is deasserted.

The exact reset value of every APB register must be documented in the
register map.

## 4.2 AXI4-Stream input

  Signal            Direction     Width Description
  ----------------- ----------- ------- ------------------------
  `s_axis_tdata`    Input            32 Input payload
  `s_axis_tkeep`    Input             4 Valid-byte indicators
  `s_axis_tlast`    Input             1 End-of-packet marker
  `s_axis_tvalid`   Input             1 Input payload is valid
  `s_axis_tready`   Output            1 DUT can accept input

### Input transfer rule

A transfer is accepted on a rising clock edge when both `TVALID` and
`TREADY` are high.

``` systemverilog
wire s_axis_transfer = s_axis_tvalid && s_axis_tready;
```

The DUT shall not store a beat when the handshake does not occur.

### Input stability rule

When the source asserts `TVALID` and the DUT deasserts `TREADY`, the
source is responsible for keeping the payload and associated sideband
fields stable until the transfer is accepted.

The verification environment should check this source-side protocol
rule.

## 4.3 AXI4-Stream output

  Signal            Direction     Width Description
  ----------------- ----------- ------- ------------------------------
  `m_axis_tdata`    Output           32 Output payload
  `m_axis_tkeep`    Output            4 Valid-byte indicators
  `m_axis_tlast`    Output            1 End-of-packet marker
  `m_axis_tvalid`   Output            1 Output payload is valid
  `m_axis_tready`   Input             1 Downstream can accept output

### Output transfer rule

``` systemverilog
wire m_axis_transfer = m_axis_tvalid && m_axis_tready;
```

The output data and sideband signals must remain stable while:

``` systemverilog
m_axis_tvalid && !m_axis_tready
```

The output valid signal must remain asserted until the transfer is
accepted, unless reset is sampled.

## 4.4 APB3 control interface

  Signal      Direction     Width Description
  ----------- ----------- ------- -------------------------------------
  `PCLK`      Input             1 Shared clock; connected to `clk`
  `PRESETn`   Input             1 Shared reset; connected to `resetn`
  `PADDR`     Input            32 Register address
  `PSEL`      Input             1 Selects this APB slave
  `PENABLE`   Input             1 Indicates access phase
  `PWRITE`    Input             1 1 = write, 0 = read
  `PWDATA`    Input            32 Write data
  `PRDATA`    Output           32 Read data
  `PREADY`    Output            1 Completes APB transfer
  `PSLVERR`   Output            1 Indicates an APB error

The initial implementation may complete every valid access without wait
states by asserting `PREADY` during the access phase. The APB
verification agent should still be written so it can support wait states
if the DUT is extended later.

### APB transfer phases

1.  **Idle:** `PSEL=0`.
2.  **Setup:** `PSEL=1`, `PENABLE=0`.
3.  **Access:** `PSEL=1`, `PENABLE=1`.
4.  Transfer completes on a rising edge where `PSEL`, `PENABLE`, and
    `PREADY` are all high.

APB control and address signals must follow the protocol's stability
requirements through the transfer.

## 4.5 Interrupt

  Signal   Direction     Width Description
  -------- ----------- ------- -----------------------------------
  `irq`    Output            1 Combined enabled interrupt status

The initial interrupt source will be the programmable almost-full
condition. Additional sources, such as packet-count events or error
status, may be added only after their behavior is specified.

------------------------------------------------------------------------

# 5. FIFO Microarchitecture

## 5.1 FIFO organization

Initial configuration:

-   Depth: 16 entries.
-   Entry width: 37 bits.
-   Write pointer: 4 bits.
-   Read pointer: 4 bits.
-   Occupancy: 5 bits.

The pointer width is:

\[ PTR_WIDTH = `\lceil `{=tex}`\log`{=tex}\_2(DEPTH) `\rceil`{=tex} \]

The occupancy width must represent values from zero through the FIFO
depth:

\[ COUNT_WIDTH = `\lceil `{=tex}`\log`{=tex}\_2(DEPTH+1) `\rceil`{=tex}
\]

For depth 16:

-   Pointer width = 4.
-   Occupancy width = 5.

## 5.2 Circular pointer behavior

The read and write pointers wrap around at the configured FIFO depth.

For a power-of-two depth, a 4-bit pointer naturally wraps from 15 to 0.

For a future parameterized implementation that permits non-power-of-two
depths, explicit wrap logic is required.

## 5.3 Occupancy behavior

Let:

-   `push` = accepted input write.
-   `pop` = accepted output read.

    Push   Pop Occupancy update
  ------ ----- ------------------
       0     0 Hold
       1     0 Increment
       0     1 Decrement
       1     1 Hold

The implementation must define whether a push is permitted on a
currently full FIFO when a pop also occurs on the same edge.

**Initial policy:** A write is accepted only when the FIFO is not full
at the beginning of the cycle. A simultaneous pop from a full FIFO does
not make that same-cycle input write acceptable. This conservative
policy simplifies the initial control logic and must be reflected in the
input ready behavior and tests.

Likewise, a pop is accepted only when the FIFO is not empty at the
beginning of the cycle. A simultaneous push into an empty FIFO does not
make the new entry available for same-cycle output transfer.

These are deliberate initial microarchitectural choices, not universal
FIFO requirements.

## 5.4 Full and empty conditions

``` systemverilog
assign empty = (occupancy == 0);
assign full  = (occupancy == DEPTH);
```

Input ready is initially:

``` systemverilog
assign s_axis_tready = !full;
```

Output valid is initially:

``` systemverilog
assign m_axis_tvalid = !empty;
```

The implementation must ensure that the output payload is meaningful
whenever output valid is asserted.

## 5.5 Almost-full threshold

A programmable threshold register determines when almost-full status
becomes active.

Initial behavior:

``` systemverilog
almost_full = (occupancy >= almost_full_threshold);
```

The threshold reset value should be documented. The threshold's legal
range is 1 through FIFO depth. Invalid programmed values should either
be rejected or clamped according to a documented policy. The first
implementation should use a clearly defined policy and test it.

## 5.6 Packet tracking

A packet is a sequence of accepted input beats ending with an accepted
beat whose `TLAST` is high.

-   Increment the input packet counter when an input handshake accepts
    `TLAST=1`.
-   Increment the output packet counter when an output handshake accepts
    `TLAST=1`.
-   Packet count in the buffer is the number of complete packet
    boundaries accepted but not yet transmitted, subject to the chosen
    counter-width and wrap policy.

For the first version, packet counters should be wide enough for
practical simulation and their wrap behavior must be specified. Do not
assume that a packet counter is identical to the number of packets
currently stored if partial packets are in flight.

The first version is a streaming FIFO with packet-boundary tracking. It
is **not** a store-and-forward packet buffer: it may begin outputting a
packet before the final beat of that packet has arrived.

## 5.7 TKEEP behavior

`TKEEP[i]` indicates whether byte lane `i` of `TDATA` is valid.

The DUT shall preserve `TKEEP` exactly from input to output.

The first version should preserve all `TKEEP` patterns. If the project
later chooses to reject illegal patterns for a particular application,
that behavior must be explicitly added to the specification.

------------------------------------------------------------------------

# 6. APB Register Map

The initial register map uses word-aligned addresses.

  ---------------------------------------------------------------------------------------------
            Offset Register                  Access            Reset value Description
  ---------------- ------------------------- ------------ ---------------- --------------------
            `0x00` `CONTROL`                 RW               `0x00000000` Enable and
                                                                           soft-control bits

            `0x04` `STATUS`                  RO               `0x00000001` FIFO and operational
                                                                           status

            `0x08` `FIFO_LEVEL`              RO               `0x00000000` Current occupancy

            `0x0C` `ALMOST_FULL_THRESHOLD`   RW               `0x0000000C` Almost-full
                                                                           threshold

            `0x10` `IRQ_ENABLE`              RW               `0x00000000` Interrupt source
                                                                           enable

            `0x14` `IRQ_STATUS`              RW1C             `0x00000000` Interrupt status,
                                                                           write-one-to-clear

            `0x18` `PACKET_IN_COUNT`         RO               `0x00000000` Accepted input
                                                                           packet boundaries

            `0x1C` `PACKET_OUT_COUNT`        RO               `0x00000000` Transmitted output
                                                                           packet boundaries

            `0x20` `IP_VERSION`              RO               `0x00010000` Project-defined
                                                                           version identifier
  ---------------------------------------------------------------------------------------------

The reset values and bit definitions below are a starting proposal and
must be frozen in D1 before RTL implementation.

## 6.1 CONTROL (`0x00`)

  --------------------------------------------------------------------------
                    Bit Name             Access             Description
  --------------------- ---------------- ------------------ ----------------
                      0 `ENABLE`         RW                 Enables normal
                                                            streaming
                                                            operation

                      1 `SOFT_RESET`     WO/self-clearing   Requests a
                                                            documented
                                                            internal reset
                                                            operation

                   31:2 Reserved         RO/ignored         Read as zero;
                                                            writes ignored
  --------------------------------------------------------------------------

The interaction between soft reset and the external reset must be
specified. The initial implementation may omit soft reset if it would
complicate the first version; if omitted, the register map must be
revised rather than exposing a nonfunctional bit.

## 6.2 STATUS (`0x04`)

     Bit Name            Access   Description
  ------ --------------- -------- --------------------------
       0 `EMPTY`         RO       FIFO empty
       1 `FULL`          RO       FIFO full
       2 `ALMOST_FULL`   RO       Threshold reached
       3 `ENABLED`       RO       Operational enable state
    31:4 Reserved        RO       Read as zero

## 6.3 FIFO_LEVEL (`0x08`)

Returns current FIFO occupancy in the least significant bits. Reserved
upper bits read as zero.

## 6.4 ALMOST_FULL_THRESHOLD (`0x0C`)

Stores the programmable threshold. Legal values are 1 through FIFO
depth. The behavior for illegal writes must be selected and tested.

## 6.5 IRQ_ENABLE (`0x10`)

Bit 0 enables the almost-full interrupt source. Other bits are reserved
in the first version.

## 6.6 IRQ_STATUS (`0x14`)

Bit 0 represents the almost-full interrupt status.

This register uses write-one-to-clear behavior:

-   Write `1` to bit 0 to clear the status.
-   Write `0` to bit 0 to leave the status unchanged.
-   Reading returns the current status.

The exact set-versus-clear priority when an interrupt event and clear
occur on the same clock edge must be specified. The recommended policy
is that a new event takes priority over a simultaneous software clear so
an event is not silently lost.

## 6.7 Packet counters

`PACKET_IN_COUNT` and `PACKET_OUT_COUNT` are read-only counters. Their
width and wrap behavior must be defined in RTL and documentation. The
first version may use 32-bit counters with natural unsigned wraparound.

------------------------------------------------------------------------

# 7. Functional Requirements

Each requirement should have a unique identifier so that it can be
linked to RTL, tests, assertions, and coverage.

  -----------------------------------------------------------------------
  ID                      Requirement             Verification evidence
  ----------------------- ----------------------- -----------------------
  FR-001                  DUT shall reset all     Reset test, assertions
                          documented state when   
                          synchronous active-low  
                          reset is sampled        

  FR-002                  DUT shall accept input  Input monitor and
                          data only on input      scoreboard
                          handshake               

  FR-003                  DUT shall preserve      End-to-end scoreboard
                          accepted data ordering  

  FR-004                  DUT shall preserve      Scoreboard
                          TKEEP                   

  FR-005                  DUT shall preserve      Scoreboard and packet
                          TLAST                   tests

  FR-006                  DUT shall not accept a  Full-boundary test
                          new beat while FIFO is  
                          full under the initial  
                          policy                  

  FR-007                  DUT shall not output a  Empty test and
                          beat while FIFO is      assertion
                          empty                   

  FR-008                  DUT shall retain output SVA and backpressure
                          payload while stalled   test

  FR-009                  DUT shall update        Scoreboard and coverage
                          occupancy correctly for 
                          push-only, pop-only,    
                          both, and neither       

  FR-010                  DUT shall expose        APB readback tests
                          correct FIFO status     
                          through APB             

  FR-011                  DUT shall support       Register and boundary
                          programmable            tests
                          almost-full threshold   

  FR-012                  DUT shall generate the  Interrupt tests
                          configured interrupt    
                          status                  

  FR-013                  DUT shall preserve      Packet scoreboard
                          packet ordering and     
                          boundaries              

  FR-014                  DUT shall implement     APB protocol tests
                          documented APB          
                          read/write behavior     

  FR-015                  DUT shall return        APB error tests
                          documented behavior for 
                          invalid addresses       

  FR-016                  DUT shall recover from  Reset-under-traffic
                          reset during traffic    test
  -----------------------------------------------------------------------

Requirements may be refined as implementation details become clearer.
Changes must be reflected in the traceability matrix.

------------------------------------------------------------------------

# 8. Verification Strategy

## 8.1 Verification philosophy

Use a layered strategy:

1.  **Lint and elaboration:** Catch syntax, width, and structural
    problems early.
2.  **Directed simulation:** Verify individual features and known corner
    cases.
3.  **Self-checking testbench:** Compare DUT behavior against an
    independent expected model.
4.  **Assertions:** Check protocol and internal invariants continuously.
5.  **Constrained-random testing:** Explore combinations not covered by
    hand-written scenarios.
6.  **Functional coverage:** Measure which meaningful scenarios have
    occurred.
7.  **Regression automation:** Re-run tests with controlled seeds and
    collect results.
8.  **Bug injection:** Demonstrate that the verification environment
    detects known faults.

Passing a test is not proof that a design is correct. Confidence comes
from multiple independent forms of evidence.

## 8.2 Verification components

The initial non-UVM environment should be organized so that it can
evolve into UVM.

  Component                   Responsibility
  --------------------------- --------------------------------------------------
  Clock/reset generator       Generate clock and reset sequences
  AXI-Stream source driver    Generate input stream traffic
  AXI-Stream sink driver      Apply output ready/backpressure
  APB driver                  Perform register reads and writes
  AXI-Stream input monitor    Observe accepted input transfers
  AXI-Stream output monitor   Observe accepted output transfers
  APB monitor                 Observe APB transfers
  Reference model             Predict expected stream behavior
  Scoreboard                  Compare observed output to expected transactions
  Coverage collector          Sample functional scenarios
  Assertions                  Check protocol and design invariants
  Test controller             Select and execute scenarios

## 8.3 Transaction model

An AXI-Stream beat transaction should contain:

``` systemverilog
class axis_transaction;
    rand bit [31:0] tdata;
    rand bit [3:0]  tkeep;
    rand bit        tlast;

    // Add constraints and utility methods as the
    // verification environment develops.
endclass
```

The transaction class is an abstraction for testbench stimulus and
observation. It is not the hardware interface itself.

## 8.4 Reference model

The reference model must be independent of the DUT's internal pointers
and memory implementation.

Conceptually, it maintains an expected queue of accepted input
transactions:

``` python
expected_queue = []

# On accepted input transfer:
expected_queue.append((data, keep, last))

# On accepted output transfer:
expected = expected_queue.pop(0)
```

The actual implementation may be written in SystemVerilog for the UVM
environment. A Python reference model can be added as an independent
cross-check or used in a separate cocotb environment.

The scoreboard should compare:

-   Data.
-   TKEEP.
-   TLAST.
-   Ordering.
-   Missing transactions.
-   Unexpected transactions.
-   Final queue state after the test drains the DUT.

The reference model must not duplicate the DUT's pointer logic.
Otherwise, the same implementation bug could appear in both and escape
detection.

## 8.5 Directed test plan

  -----------------------------------------------------------------------
  Test ID                 Scenario                Expected result
  ----------------------- ----------------------- -----------------------
  TC-001                  Reset from idle         All reset values
                                                  correct

  TC-002                  One-beat packet         One correct output beat

  TC-003                  Multi-beat packet       Correct order and TLAST

  TC-004                  Multiple packets        No packet interleaving
                                                  or reordering

  TC-005                  Fill FIFO               Occupancy reaches
                                                  depth; input
                                                  backpressure

  TC-006                  Drain FIFO              Occupancy returns to
                                                  zero

  TC-007                  Read while empty        No output transfer

  TC-008                  Write while full        No input transfer under
                                                  initial policy

  TC-009                  Simultaneous read/write Occupancy holds; data
                                                  integrity maintained

  TC-010                  Output stalled          Output payload remains
                                                  stable

  TC-011                  Input source stalled    Source holds valid
                                                  payload stable

  TC-012                  Partial TKEEP           TKEEP preserved

  TC-013                  APB register write/read Correct register
                                                  behavior

  TC-014                  Invalid APB address     Documented error
                                                  response

  TC-015                  Almost-full threshold   Status changes at
                                                  expected occupancy

  TC-016                  Interrupt               IRQ follows status and
                          enable/disable          enable

  TC-017                  IRQ write-one-to-clear  Status clears according
                                                  to priority policy

  TC-018                  Reset during traffic    Reset recovery matches
                                                  specification

  TC-019                  Long randomized stream  No loss, duplication,
                                                  or reordering

  TC-020                  Repeated fill/drain     Correct wraparound and
                          cycles                  occupancy
  -----------------------------------------------------------------------

## 8.6 Constrained-random scenarios

Randomization should be controlled and reproducible.

Stimulus dimensions:

-   Input valid duty cycle.
-   Output ready duty cycle.
-   Packet length.
-   Number of packets.
-   TKEEP pattern.
-   Gaps between packets.
-   APB access timing.
-   Threshold configuration.
-   Reset timing, constrained to legal test windows.

Random tests should include directed constraints to target important
boundaries rather than relying on unconstrained randomness.

Every failing randomized test must record its seed and enough context to
reproduce the failure.

------------------------------------------------------------------------

# 9. SystemVerilog Assertions

Assertions should be introduced as the RTL and interfaces stabilize.

The examples below are conceptual starting points. Signal names,
sampling details, reset disable behavior, and tool support must be
checked in the final implementation.

## 9.1 Output stability under backpressure

If the output is valid but the receiver is not ready, the output payload
and sideband information must remain stable on the next sampled cycle.

``` systemverilog
property p_output_stable_when_stalled;
    @(posedge clk) disable iff (!resetn)
    (m_axis_tvalid && !m_axis_tready)
    |=> (m_axis_tvalid &&
         $stable({m_axis_tdata, m_axis_tkeep, m_axis_tlast}));
endproperty

assert property (p_output_stable_when_stalled);
```

Because reset is synchronous in this project, the final assertion
reset-disable strategy should be reviewed carefully. The property must
not accidentally mask or misinterpret a reset transition.

## 9.2 Occupancy bounds

``` systemverilog
property p_occupancy_in_range;
    @(posedge clk) disable iff (!resetn)
    occupancy <= DEPTH;
endproperty

assert property (p_occupancy_in_range);
```

Also consider checking that occupancy never becomes negative. Since
occupancy is unsigned, underflow must be prevented by the control logic
and checked through transition properties or a reference model.

## 9.3 Empty and full consistency

``` systemverilog
assert property (@(posedge clk) disable iff (!resetn)
    empty == (occupancy == 0));

assert property (@(posedge clk) disable iff (!resetn)
    full == (occupancy == DEPTH));
```

## 9.4 No accepted read when empty

Check that the DUT never performs an internal pop when the FIFO is empty
under the specified pre-edge semantics.

## 9.5 APB protocol checks

Add checks for:

-   Setup phase preceding access phase.
-   Address and control stability during wait states.
-   Transfer completion only in access phase with `PREADY`.
-   Correct response behavior on invalid addresses.

## 9.6 Assertion evidence

For each assertion, document:

-   Assertion ID.
-   Requirement ID.
-   Property description.
-   Source file and line.
-   Whether it passed in regression.
-   Whether a deliberate bug caused it to fail.

------------------------------------------------------------------------

# 10. Functional Coverage Plan

Coverage should measure meaningful behavior, not simply activity.

## 10.1 FIFO occupancy coverage

Suggested bins:

  Bin         Occupancy range
  ----------- -----------------
  Empty       0
  Low         1--4
  Medium      5--11
  Near full   12--15
  Full        16

## 10.2 Handshake coverage

Cover:

-   Input valid and ready.
-   Input valid without ready.
-   Output valid and ready.
-   Output valid without ready.
-   Input and output accepted in the same cycle.
-   Input idle while output active.
-   Output idle while input active.

## 10.3 Packet coverage

Cover:

-   Single-beat packet.
-   Two-beat packet.
-   Medium packet.
-   Packet spanning many FIFO entries.
-   Back-to-back packets.
-   Packet with partial final beat.
-   Packet transmission under backpressure.

## 10.4 APB coverage

Cover:

-   Read each implemented register.
-   Write each writable register.
-   Read-only register write attempt.
-   Invalid address.
-   Interrupt enable and disable.
-   Threshold minimum, typical, and maximum legal values.
-   Invalid threshold behavior.

## 10.5 Cross coverage

Useful crosses include:

-   FIFO occupancy × push/pop operation.
-   FIFO occupancy × output backpressure.
-   Packet length × backpressure.
-   TKEEP pattern × TLAST.
-   APB operation × register type.
-   Threshold configuration × interrupt status.

## 10.6 Coverage closure criteria

Do not define success as an arbitrary percentage alone.

A release candidate should require:

-   Every planned functional coverage bin hit or explicitly waived.
-   Every required directed test passing.
-   No unexplained assertion failures.
-   No unexplained scoreboard mismatches.
-   All waivers documented with rationale.
-   Regression seeds recorded.
-   Coverage exclusions reviewed.

Code coverage and functional coverage are different. Code coverage can
help identify unexecuted RTL, but it does not prove that the important
functional scenarios were tested.

------------------------------------------------------------------------

# 11. UVM Environment Architecture

The UVM environment will be developed after the basic RTL and non-UVM
testbench are stable.

## 11.1 Proposed hierarchy

``` text
packet_buffer_test
|
+-- packet_buffer_env
    |
    +-- apb_agent
    |   +-- apb_sequencer
    |   +-- apb_driver
    |   +-- apb_monitor
    |
    +-- axis_input_agent
    |   +-- axis_sequencer
    |   +-- axis_driver
    |   +-- axis_monitor
    |
    +-- axis_output_agent
    |   +-- axis_sequencer
    |   +-- axis_driver
    |   +-- axis_monitor
    |
    +-- packet_buffer_scoreboard
    |
    +-- packet_buffer_coverage
    |
    +-- virtual_sequencer
```

## 11.2 UVM concepts to demonstrate

  UVM concept              Application
  ------------------------ --------------------------------------
  `uvm_sequence_item`      APB and AXI transactions
  `uvm_sequence`           Directed and randomized traffic
  `uvm_sequencer`          Transaction arbitration
  `uvm_driver`             Pin-level protocol driving
  `uvm_monitor`            Passive transaction observation
  `uvm_agent`              Encapsulated protocol environment
  `uvm_env`                Complete verification environment
  `uvm_test`               Test configuration and execution
  Analysis ports           Publish observed transactions
  TLM analysis FIFO        Decouple monitors and scoreboard
  Configuration database   Pass virtual interfaces and settings
  Factory                  Component and sequence overrides
  Objections               Control test completion
  Phases                   Build, connect, run, report

## 11.3 UVM tests

At minimum, implement:

-   `reset_test`
-   `single_packet_test`
-   `multi_packet_test`
-   `fifo_full_test`
-   `fifo_empty_test`
-   `backpressure_test`
-   `apb_register_test`
-   `interrupt_test`
-   `random_stream_test`
-   `reset_during_traffic_test`

## 11.4 UVM implementation caveat

UVM simulator support varies. Verilator has UVM support, but it is not
interchangeable with every commercial simulator in every feature and
version.

Before committing to a simulator for UVM, validate:

1.  UVM package compilation.
2.  Class and factory support.
3.  Required TLM features.
4.  Assertion support needed by the environment.
5.  Coverage support needed by the project.

EDA Playground or another simulator with UVM support may be useful for
early experiments. Keep the RTL and testbench portable and document any
simulator-specific limitations.

------------------------------------------------------------------------

# 12. Python Regression Automation

Python will be used to manage tests and collect results.

## 12.1 Regression runner responsibilities

The script should:

1.  Read a test list.
2.  Accept a seed or generate one.
3.  Invoke the simulator.
4.  Capture standard output and standard error.
5.  Record the exit status.
6.  Identify pass/fail.
7.  Preserve logs for failures.
8.  Generate a summary report.
9.  Support rerunning a specific test and seed.

## 12.2 Example command-line interface

``` bash
python3 scripts/run_regression.py \
    --test random_stream_test \
    --seed 12345
```

Run a small regression:

``` bash
python3 scripts/run_regression.py \
    --suite smoke \
    --seed 1000
```

Run multiple seeds:

``` bash
python3 scripts/run_regression.py \
    --suite random \
    --seeds 1000 1001 1002 1003
```

The exact arguments will be implemented in the script.

## 12.3 Example regression report

``` text
================================================
Packet Buffer Verification Regression
================================================

Test: single_packet_test       PASS
Test: multi_packet_test        PASS
Test: fifo_full_test           PASS
Test: backpressure_test        PASS
Test: apb_register_test        PASS
Test: random_stream_test       FAIL

Seed: 1002

Total tests: 6
Passed:      5
Failed:      1

Failure:
Scoreboard mismatch at output transaction 127

Log:
results/logs/random_stream_test_1002.log
================================================
```

## 12.4 Python skills demonstrated

-   Process execution.
-   Argument parsing.
-   File and directory handling.
-   Log parsing.
-   Exception handling.
-   Data structures.
-   JSON or CSV reporting.
-   Reproducible test execution.

## 12.5 Optional cocotb extension

After the primary SystemVerilog/UVM environment is complete, implement a
small independent cocotb environment for the FIFO or packet buffer.

Use Python to:

-   Generate transactions.
-   Maintain an expected queue.
-   Apply backpressure.
-   Compare outputs.
-   Reuse randomized test scenarios.

This extension makes use of the existing Python test-automation
background.

------------------------------------------------------------------------

# 13. Simulation and Tool Strategy

## 13.1 Initial local environment

Target platform: Ubuntu under WSL2.

Suggested tools:

  Tool             Purpose
  ---------------- ------------------------------
  Verilator        RTL linting and simulation
  GTKWave          Waveform inspection
  GNU Make         Build and test orchestration
  Python 3         Automation
  Git              Version control
  EDA Playground   Browser-based experiments

Install the basic tools:

``` bash
sudo apt update

sudo apt install -y \
    verilator \
    gtkwave \
    make \
    git \
    python3 \
    python3-venv \
    python3-pip
```

Verify:

``` bash
verilator --version
gtkwave --version
make --version
git --version
python3 --version
```

Version-specific support must be checked before selecting the final UVM
and coverage flow.

## 13.2 Suggested directory layout

``` text
axi_stream_packet_buffer/
|
+-- docs/
|   +-- design_spec.md
|   +-- architecture.md
|   +-- interface_spec.md
|   +-- register_map.md
|   +-- verification_plan.md
|   +-- coverage_plan.md
|   +-- requirements_traceability.md
|   +-- bug_log.md
|
+-- rtl/
|   +-- fifo.sv
|   +-- axis_packet_buffer.sv
|   +-- apb_registers.sv
|   +-- packet_buffer_top.sv
|
+-- tb/
|   +-- interfaces/
|   +-- packages/
|   +-- agents/
|   |   +-- apb_agent/
|   |   +-- axis_agent/
|   +-- scoreboard/
|   +-- reference_model/
|   +-- sequences/
|   +-- assertions/
|   +-- coverage/
|   +-- tests/
|
+-- scripts/
|   +-- run_regression.py
|   +-- generate_report.py
|
+-- sim/
|   +-- Makefile
|   +-- simulator_config/
|
+-- results/
|   +-- logs/
|   +-- waveforms/
|   +-- coverage/
|   +-- summaries/
|
+-- .github/
|   +-- workflows/
|       +-- regression.yml
|
+-- README.md
+-- .gitignore
```

Create only the directories needed for the current deliverable. Avoid
committing large generated build directories, temporary files, or
unnecessary waveform dumps.

## 13.3 Simulation workflow

The normal development loop should be:

``` text
Edit RTL or testbench
        |
        v
Run lint
        |
        v
Compile / elaborate
        |
        v
Run directed test
        |
        v
Check scoreboard and assertions
        |
        v
Inspect waveform if failure occurs
        |
        v
Fix issue and add regression test
        |
        v
Run regression
        |
        v
Review coverage
```

------------------------------------------------------------------------

# 14. Deliverables and Milestones

The project is organized into eight deliverables. The estimated schedule
assumes approximately 2--3 hours of focused work per day and is a
planning estimate, not a guarantee.

## D1 --- Specification and Verification Plan

**Estimated duration:** 1 week

### Learn

-   Digital design architecture.
-   Synchronous FIFO operation.
-   AXI4-Stream handshaking.
-   APB3 transfer phases.
-   Functional requirements.
-   Verification planning.

### Implement/document

-   Top-level block diagram.
-   Interface table.
-   Functional specification.
-   Register map.
-   Requirement identifiers.
-   Directed test plan.
-   Coverage plan.

### Acceptance criteria

-   Every interface signal is defined.
-   Reset behavior is unambiguous.
-   Full/empty and simultaneous read/write behavior is specified.
-   Register reset values and access policies are documented.
-   Every functional requirement has planned verification evidence.

### Repository output

``` text
docs/design_spec.md
docs/architecture.md
docs/interface_spec.md
docs/register_map.md
docs/verification_plan.md
```

## D2 --- FIFO RTL

**Status:** ✅ COMPLETED

**Estimate:** 1--2 weeks

### Learn

-   SystemVerilog modules and packages.
-   `logic`, `parameter`, `localparam`.
-   `always_ff` and `always_comb`.
-   Blocking versus nonblocking assignments.
-   Pointer arithmetic and wraparound.
-   Counters and status flags.
-   Reset coding.

### Implement

-   Parameterized FIFO.
-   Memory array.
-   Read pointer.
-   Write pointer.
-   Occupancy counter.
-   Full and empty flags.
-   Correct simultaneous push/pop handling.

### Acceptance criteria

-   ✅ FIFO passes directed write/read scenarios.
-   ✅ Data ordering is correct.
-   ✅ Full and empty transitions are correct.
-   ✅ Pointer wraparound is correct.
-   ✅ Occupancy remains within legal bounds.
-   ✅ Reset returns the FIFO to empty.

### Repository output

``` text
rtl/fifo.sv
tb/fifo_tb.sv
sim/Makefile
```

## D3 --- AXI4-Stream Datapath

**Status:** ✅ COMPLETED

**Estimated duration:** 1--2 weeks

### Learn

-   Valid/ready handshaking.
-   Backpressure.
-   Transaction acceptance.
-   Packet boundary handling.
-   Throughput and latency.
-   Sideband data preservation.

### Implement

-   Input handshake logic.
-   Output handshake logic.
-   FIFO integration.
-   TKEEP and TLAST storage.
-   Backpressure behavior.

### Acceptance criteria

-   No data loss under randomized stalls.
-   No duplicate or reordered transfers.
-   Output remains stable under backpressure.
-   TKEEP and TLAST are preserved.
-   Full and empty behavior matches the specification.

### Repository output

``` text
rtl/axis_packet_buffer.sv
tb/axis_datapath_tb.sv
docs/axis_verification_results.md
```

### D3 verification evidence

-   D2 FIFO regression: 14 tests passed, 0 failed.
-   D3 datapath regression: passed at the default depth of 16.
-   Non-power-of-two datapath smoke test: passed at depth 5.
-   Commands, tool version, and verification scope are recorded in `docs/axis_verification_results.md`.

## D4 --- APB3 Control and Registers

**Estimated duration:** 1 week

### Learn

-   APB3 protocol.
-   Register interfaces.
-   Read/write access policies.
-   Read-only and write-one-to-clear registers.
-   Hardware/software status interaction.

### Implement

-   APB3 slave.
-   Register read mux.
-   Register write logic.
-   Status registers.
-   Threshold configuration.
-   Interrupt enable/status.

### Acceptance criteria

-   All documented register accesses work.
-   Read-only writes follow the defined policy.
-   Invalid address behavior is correct.
-   Threshold changes affect status as specified.
-   Interrupt enable and clear behavior are correct.

### Repository output

``` text
rtl/apb_registers.sv
tb/apb_register_tb.sv
docs/register_test_results.md
```

## D5 --- SystemVerilog Verification Environment

**Estimated duration:** 1--2 weeks

### Learn

-   SystemVerilog classes.
-   Transactions.
-   Interfaces and clocking blocks.
-   Drivers and monitors.
-   Scoreboards.
-   Golden reference models.

### Implement

-   AXI source driver.
-   AXI sink/backpressure driver.
-   APB driver.
-   Passive monitors.
-   Transaction classes.
-   Reference queue.
-   Scoreboard.
-   Directed tests.

### Acceptance criteria

-   Testbench is self-checking.
-   Data, TKEEP, TLAST, and ordering are checked.
-   Tests do not rely on DUT internal pointers for expected results.
-   Failures identify useful transaction context.
-   Directed tests pass.

### Repository output

``` text
tb/interfaces/
tb/packages/
tb/reference_model/
tb/scoreboard/
tb/tests/
```

## D6 --- UVM Environment

**Estimated duration:** 2--3 weeks

### Learn

-   UVM component hierarchy.
-   Sequence items.
-   Drivers and monitors.
-   Agents and environments.
-   Sequencers and sequences.
-   Analysis ports and TLM.
-   Factory and configuration database.
-   UVM phases and objections.

### Implement

-   APB agent.
-   AXI input agent.
-   AXI output agent.
-   Virtual sequencer.
-   Scoreboard integration.
-   Reusable tests.
-   Test configuration.

### Acceptance criteria

-   Agents can be configured active or passive where appropriate.
-   Monitors publish observed transactions.
-   Scoreboard receives transactions through documented TLM connections.
-   Directed tests run through UVM.
-   At least one constrained-random sequence runs reproducibly.

### Repository output

``` text
tb/agents/
tb/sequences/
tb/tests/
tb/packet_buffer_env.sv
```

## D7 --- Assertions, Randomization, and Coverage

**Estimated duration:** 2 weeks

### Learn

-   SVA syntax and temporal operators.
-   Immediate versus concurrent assertions.
-   Constrained randomization.
-   Functional coverage.
-   Coverpoints, bins, and crosses.
-   Coverage closure and exclusions.

### Implement

-   Protocol assertions.
-   FIFO invariant assertions.
-   Random packet sequences.
-   Backpressure stress tests.
-   Coverage groups.
-   Coverage reports.
-   Bug injection and detection.

### Acceptance criteria

-   Required assertions are active in simulation.
-   Assertions detect selected deliberate faults.
-   Planned functional coverage bins are hit or waived.
-   Random seeds are recorded.
-   Failure reproduction is demonstrated.
-   No unexplained scoreboard or assertion failures remain in the
    release regression.

### Repository output

``` text
tb/assertions/
tb/coverage/
docs/coverage_plan.md
docs/coverage_results.md
docs/bug_log.md
```

## D8 --- Regression, CI, and Portfolio

**Estimated duration:** 1 week

### Learn

-   Regression management.
-   Python process control.
-   Log parsing.
-   Reproducible builds.
-   CI workflows.
-   Technical documentation.

### Implement

-   Python regression runner.
-   Seed management.
-   Result summaries.
-   Failure log preservation.
-   GitHub Actions workflow.
-   Final README.
-   Architecture and waveform images.

### Acceptance criteria

-   A clean checkout can be built using documented commands.
-   Smoke regression runs reproducibly.
-   Failures return a nonzero status.
-   Logs and seeds are preserved.
-   CI runs the supported smoke tests.
-   README accurately describes capabilities and limitations.

### Repository output

``` text
scripts/run_regression.py
scripts/generate_report.py
.github/workflows/regression.yml
README.md
```

------------------------------------------------------------------------

# 15. Requirements Traceability Matrix

Maintain this table as the project grows.

  ------------------------------------------------------------------------------
  Requirement    RTL location      Test           Assertion      Coverage
  -------------- ----------------- -------------- -------------- ---------------
  FR-001 Reset   FIFO/control      TC-001         Reset checks   Reset sampled

  FR-002 Input   AXIS input        TC-002/019     Protocol       Input transfer
  handshake                                       checks         

  FR-003         FIFO/datapath     TC-003/019     Scoreboard     Multi-beat
  Ordering                                                       packets

  FR-004 TKEEP   FIFO/datapath     TC-012         Optional       TKEEP patterns
                                                  stability      

  FR-005 TLAST   FIFO/datapath     TC-003         Packet checks  TLAST
                                                                 combinations

  FR-006 Full    FIFO              TC-005/008     Occupancy      Full and
  behavior                                        checks         near-full

  FR-007 Empty   FIFO              TC-007         Empty          Empty
  behavior                                        consistency    

  FR-008 Output  AXIS output       TC-010         Output         Stalled output
  stability                                       stability      

  FR-009         FIFO              TC-009         Occupancy      Push/pop cross
  Occupancy                                       bounds         

  FR-010 APB     Register block    TC-013         APB checks     Register reads
  status                                                         

  FR-011         Register/status   TC-015         Status         Threshold bins
  Threshold                                       consistency    

  FR-012         IRQ logic         TC-016/017     IRQ checks     Enable/status
  Interrupt                                                      cross

  FR-013 Packet  Datapath          TC-003/004     Scoreboard     Packet lengths
  integrity                                                      

  FR-014 APB     APB slave         TC-013         APB protocol   APB phases
  protocol                                                       

  FR-015 Invalid APB slave         TC-014         Response       Invalid access
  address                                         checks         

  FR-016 Reset   All blocks        TC-018         Reset checks   Reset during
  recovery                                                       activity
  ------------------------------------------------------------------------------

The matrix should be updated whenever a requirement, test, assertion, or
RTL module changes.

------------------------------------------------------------------------

# 16. Bug Injection and Debugging Plan

A strong verification portfolio should demonstrate that the testbench
can detect defects, not only that the DUT passes tests.

Introduce controlled bugs on a separate branch or in a dedicated
bug-injection configuration.

Suggested bugs:

  -----------------------------------------------------------------------
  Bug                                 Expected detection
  ----------------------------------- -----------------------------------
  Incorrect FIFO pointer wrap         Scoreboard mismatch or boundary
                                      test failure

  Incorrect occupancy update on       Occupancy assertion or scoreboard
  simultaneous push/pop               

  Output data changes during stall    SVA failure

  TLAST not stored                    Packet scoreboard mismatch

  TKEEP bit lost                      Scoreboard mismatch

  Incorrect threshold comparison      Threshold boundary test

  IRQ clear priority incorrect        Interrupt test

  APB write occurs in setup phase     APB protocol assertion/test
  -----------------------------------------------------------------------

For each bug, document:

-   Bug identifier.
-   Injected defect.
-   Expected symptom.
-   Test that detects it.
-   Actual failure message.
-   Root cause.
-   Fix.
-   Regression test added to prevent recurrence.

Do not leave injected defects in the release branch.

------------------------------------------------------------------------

# 17. Git and Engineering Workflow

## 17.1 Repository initialization

``` bash
mkdir -p ~/asic-learning/axi_stream_packet_buffer
cd ~/asic-learning/axi_stream_packet_buffer

git init
```

Suggested initial commit sequence:

``` text
docs: add initial project specification
rtl: implement parameterized synchronous FIFO
tb: add FIFO directed testbench
rtl: integrate AXI4-Stream datapath
rtl: add APB3 register interface
tb: add self-checking scoreboard
uvm: add reusable protocol agents
verify: add assertions and coverage
scripts: add regression automation
ci: add smoke regression workflow
docs: publish final verification results
```

## 17.2 Branch strategy

-   `main`: stable, documented project.
-   `develop`: integration work.
-   `feature/*`: individual implementation features.
-   `bug-injection/*`: deliberate verification experiments.

Use small commits with meaningful messages. Do not commit generated
build output, large temporary files, or confidential commercial IP.

## 17.3 Code review checklist

For each RTL change, review:

-   Is every state variable assigned in the correct process?
-   Are sequential assignments nonblocking?
-   Are combinational outputs assigned on every path?
-   Are widths and signedness explicit?
-   Are parameter boundary cases considered?
-   Is reset behavior consistent?
-   Can counters overflow or underflow?
-   Are protocol handshakes correctly qualified?
-   Is there a corresponding test?
-   Are requirements and documentation updated?

------------------------------------------------------------------------

# 18. Final Portfolio and Resume Evidence

## 18.1 GitHub README contents

The final README should include:

1.  Project summary.
2.  Architecture diagram.
3.  Feature list.
4.  Interface description.
5.  Toolchain and versions.
6.  Build instructions.
7.  Test execution instructions.
8.  Test-plan summary.
9.  Assertion summary.
10. Functional coverage summary.
11. Regression results.
12. Example waveform screenshots.
13. Known limitations.
14. Future improvements.

## 18.2 Evidence to publish

Publish actual, reproducible results:

-   RTL source.
-   Verification source.
-   Build and simulation scripts.
-   Regression summary.
-   Random seeds.
-   Coverage report or summarized coverage table.
-   Selected waveform screenshots.
-   Bug-injection reports.
-   Requirement traceability matrix.
-   Architecture diagram.

Do not publish fabricated coverage percentages or claim a test passed if
it has not been run.

## 18.3 Target resume entry

Use this as a future target, not as a claim of completed work.

**APB-Controlled AXI4-Stream Packet Buffer \| SystemVerilog, UVM, SVA,
Python, Verilator**

-   Designed a parameterized AXI4-Stream packet-buffer IP with
    APB3-based control/status registers, configurable FIFO thresholds,
    packet tracking, and backpressure handling.
-   Developed a reusable SystemVerilog/UVM verification environment with
    protocol agents, constrained-random sequences, transaction-level
    scoreboarding, and an independent reference model.
-   Implemented SystemVerilog Assertions and functional coverage to
    verify protocol compliance, FIFO boundary conditions, simultaneous
    transactions, reset behavior, and packet integrity.
-   Automated simulation regressions using Python, including
    reproducible random seeds, failure reporting, waveform debugging,
    and coverage analysis.

After completion, replace generic descriptions with measured details,
such as number of tests, supported configurations, coverage results, and
bugs detected.

------------------------------------------------------------------------

# 19. Learning Resources

Use official specifications and documentation as the primary references.
Tutorials are useful for learning, but protocol behavior should be
checked against the relevant specification.

## Digital design and SystemVerilog

-   [HDLBits](https://hdlbits.01xz.net/wiki/Main_Page) --- Verilog
    coding practice.
-   [Nandland](https://nandland.com/) --- Digital logic and HDL
    tutorials.
-   [ChipVerify
    SystemVerilog](https://www.chipverify.com/systemverilog/systemverilog-tutorial)
    --- SystemVerilog examples.
-   [EDA Playground](https://www.edaplayground.com/) --- Browser-based
    HDL simulation.

## Protocols

-   [Arm AMBA
    specifications](https://developer.arm.com/Architectures/AMBA) ---
    APB and AXI protocol specifications.
-   [Arm AMBA AXI-Stream
    documentation](https://developer.arm.com/documentation/ihi0051/latest/)
    --- AXI4-Stream protocol reference. Confirm the applicable
    specification revision before implementation.

## Verification and UVM

-   [Verification Academy](https://verificationacademy.com/) ---
    SystemVerilog, SVA, and UVM learning material.
-   [Accellera](https://accellera.org/) --- UVM standards and reference
    implementations.
-   [UVM documentation and
    downloads](https://accellera.org/downloads/standards/uvm) ---
    Official UVM resources.

## Simulation and automation

-   [Verilator documentation](https://verilator.org/guide/latest/) ---
    Linting, simulation, and supported language features.
-   [GTKWave](https://gtkwave.sourceforge.net/) --- Waveform viewer.
-   [cocotb documentation](https://docs.cocotb.org/) --- Python-based
    hardware verification.
-   [GitHub Actions documentation](https://docs.github.com/en/actions)
    --- CI workflow automation.

------------------------------------------------------------------------

# 20. Weekly Study Routine

A practical daily schedule for 2--3 hours:

  Activity                                                         Time
  -------------------------------------------------------- ------------
  Study the concept required for the current deliverable     30--40 min
  Design or implement RTL/testbench                          60--75 min
  Simulate, debug, and review waveforms                      30--40 min
  Document decisions and update Git                          15--20 min

The schedule is flexible. Debugging may take longer than coding,
especially when learning timing and protocol behavior.

A good working rule is:

**Every study session should advance a project artifact.**

Examples:

-   Learn FIFO pointer logic → update the FIFO architecture or RTL.
-   Learn APB setup/access phases → add APB timing diagrams and tests.
-   Learn SVA → add assertions to the project.
-   Learn constrained randomization → add a reusable sequence.
-   Learn Python subprocess handling → improve the regression runner.

Avoid spending several weeks watching courses without producing code,
documentation, or test evidence.

------------------------------------------------------------------------

# 21. Definition of Done

The project is ready to present as a completed portfolio project when
all applicable criteria below are met.

## Design

-   [ ] Specification is complete and internally consistent.
-   [ ] RTL is parameterized where intended.
-   [ ] APB3 interface behaves as specified.
-   [ ] AXI4-Stream input/output behave as specified.
-   [ ] FIFO boundary behavior is correct.
-   [ ] Reset behavior is documented and verified.
-   [ ] No known unresolved functional bugs remain.

## Verification

-   [ ] Directed tests pass.
-   [ ] Constrained-random tests pass for recorded seeds.
-   [ ] Scoreboard checks data and sideband integrity.
-   [ ] Assertions are enabled and reviewed.
-   [ ] Functional coverage is collected and reviewed.
-   [ ] Planned coverage bins are hit or justified as waived.
-   [ ] Bug-injection experiments demonstrate detection.
-   [ ] Regression results are reproducible.

## Automation and documentation

-   [ ] Regression runner works from a clean checkout.
-   [ ] Failure logs and seeds are preserved.
-   [ ] Build instructions are tested.
-   [ ] CI smoke tests run successfully.
-   [ ] Architecture and interface diagrams are published.
-   [ ] README accurately reports tool versions and limitations.
-   [ ] Resume claims are supported by repository evidence.

------------------------------------------------------------------------

# 22. Future Extensions

After completing the main project, possible extensions include:

1.  UVM Register Abstraction Layer (RAL).
2.  More AXI4-Stream data widths and FIFO depths.
3.  Multiple clock domains with asynchronous FIFO design.
4.  Formal verification of FIFO safety properties.
5.  Performance and throughput analysis.
6.  Cocotb-based independent verification.
7.  C++ reference-model integration through DPI-C.
8.  Additional interrupt sources and error reporting.
9.  Packet-level store-and-forward mode.
10. More advanced AXI protocol verification.

These are optional extensions. Completing and documenting the core
design and verification environment is more valuable than beginning many
advanced features without finishing them.

------------------------------------------------------------------------

# 23. Project Revision History

  -----------------------------------------------------------------------
  Version                 Status                  Description
  ----------------------- ----------------------- -----------------------
  0.1                     Initial plan            Project concept,
                                                  architecture,
                                                  deliverables, and
                                                  verification strategy

  1.0                     To be approved          Frozen functional
                                                  requirements, interface
                                                  behavior, and register
                                                  map

  1.1+                    Future                  Changes after design
                                                  review and
                                                  implementation feedback
  -----------------------------------------------------------------------

------------------------------------------------------------------------

# 24. Immediate Next Steps

The first task is **D1: Specification and Verification Plan**.

Before writing the FIFO RTL:

1.  Create the repository and directory structure.
2.  Review the AXI4-Stream handshake rules.
3.  Review APB3 setup and access phases.
4.  Finalize reset behavior.
5.  Finalize FIFO simultaneous read/write behavior.
6.  Finalize register definitions and reset values.
7.  Complete the functional requirement and test traceability tables.

The initial design choices in this document are a working baseline. Any
unresolved detail should be explicitly decided before RTL
implementation.

**The engineering goal:** Build a complete, reproducible, self-checking
hardware IP verification project that demonstrates the ability to
understand a specification, design an implementation, develop a reusable
verification environment, find bugs, measure coverage, and communicate
results clearly.
