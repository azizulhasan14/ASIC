# Requirements Traceability Matrix

Each functional requirement is linked to its planned verification evidence (tests, assertions, coverage). Update this matrix whenever a requirement or test changes.

| ID      | Requirement                                                        | Verification evidence        | Test(s)  | Assertion(s) | Coverage |
|---------|--------------------------------------------------------------------|------------------------------|----------|--------------|----------|
| FR-001  | DUT shall reset all documented state when synchronous active-low reset is sampled | Reset test, assertions | TC-001, TC-018 | Reset checks | Reset bins |
| FR-002  | DUT shall accept input data only on input handshake                | Input monitor and scoreboard | TC-002, TC-019 | Input handshake checks | Handshake coverage |
| FR-003  | DUT shall preserve accepted data ordering                          | End-to-end scoreboard        | TC-003, TC-004, TC-019 | — | Packet coverage |
| FR-004  | DUT shall preserve TKEEP                                           | Scoreboard                   | TC-012, TC-019 | — | TKEEP × TLAST cross |
| FR-005  | DUT shall preserve TLAST                                           | Scoreboard and packet tests  | TC-002, TC-003 | — | Packet coverage |
| FR-006  | DUT shall not accept a new beat while FIFO is full under the initial policy | Full-boundary test  | TC-005, TC-008 | Full consistency | Occupancy: Full bin |
| FR-007  | DUT shall not output a beat while FIFO is empty                    | Empty test and assertion     | TC-007      | No read when empty | Occupancy: Empty bin |
| FR-008  | DUT shall retain output payload while stalled                      | SVA and backpressure test    | TC-010, TC-019 | `p_output_stable_when_stalled` | Output backpressure cross |
| FR-009  | DUT shall update occupancy correctly for push-only, pop-only, both, and neither | Scoreboard and coverage | TC-005, TC-006, TC-009, TC-020 | Occupancy bounds | Occupancy × push/pop cross |
| FR-010  | DUT shall expose correct FIFO status through APB                   | APB readback tests           | TC-013      | — | APB register coverage |
| FR-011  | DUT shall support programmable almost-full threshold               | Register and boundary tests  | TC-015      | — | Threshold min/typ/max bins |
| FR-012  | DUT shall generate the configured interrupt status                 | Interrupt tests              | TC-016, TC-017 | — | Threshold × IRQ status cross |
| FR-013  | DUT shall preserve packet ordering and boundaries                  | Packet scoreboard            | TC-004, TC-019 | — | Packet coverage |
| FR-014  | DUT shall implement documented APB read/write behavior             | APB protocol tests           | TC-013      | APB protocol checks | APB operation × register type cross |
| FR-015  | DUT shall return documented behavior for invalid addresses         | APB error tests              | TC-014      | — | Invalid address bin |
| FR-016  | DUT shall recover from reset during traffic                        | Reset-under-traffic test     | TC-018      | — | Reset timing bin |

## D2 Deliverables Complete

| File | Status | Description |
|------|--------|-------------|
| `rtl/fifo.sv` | ✅ Complete | Parameterizable FIFO RTL (DEPTH=16, DATA_WIDTH=32, TKEEP=4, TLAST=1) |
| `tb/fifo_tb.sv` | ✅ Complete | Self-checking testbench with directed tests |
| `sim/Makefile` | ✅ Complete | Verilator-based build system |

## D3 AXI4-Stream Datapath

| File | Status | Description |
|------|--------|-------------|
| `rtl/axis_packet_buffer.sv` | Implemented | Thin wrapper around the D2 FIFO; FIFO remains the sole owner of stream handshakes |
| `tb/axis_datapath_tb.sv` | Implemented | Interface-level scoreboard and directed/random datapath checks |
| `sim/Makefile` | Extended | `axis_sim` target uses a separate Verilator build directory |

The D3 test exercises reset, empty/full boundaries, output stalls, data and sideband ordering, and deterministic backpressure traffic. Run `make axis_sim` for D3 and `make sim` for the existing D2 FIFO regression. Test results are recorded in `docs/axis_verification_results.md`.

## D2 Test Coverage

| Test | Status | Description |
|------|--------|-------------|
| TC-001 | ✅ Pass | Reset from idle |
| TC-002 | ✅ Pass | One-beat packet |
| TC-003 | ✅ Pass | Multi-beat packet |
| TC-004 | ✅ Pass | Multiple packets |
| TC-005 | ✅ Pass | Fill FIFO |
| TC-006 | ✅ Pass | Drain FIFO |
| TC-007 | ✅ Pass | Read while empty |
| TC-008 | ✅ Pass | Write while full |
| TC-009 | ✅ Pass | Simultaneous read/write |
| TC-010 | ✅ Pass | Output stalled |
| TC-011 | ✅ Pass | Input source stalled |
| TC-012 | ✅ Pass | Partial TKEEP |
| TC-020 | ✅ Pass | Wraparound and occupancy |

## Acceptance Criteria Status

- ✅ FIFO passes directed write/read scenarios
- ✅ Data ordering is correct (TC-002, TC-003, TC-004)
- ✅ Full and empty transitions are correct (TC-005, TC-006, TC-007)
- ✅ Pointer wraparound is correct (TC-020)
- ✅ Occupancy remains within legal bounds (TC-005, TC-006, TC-009, TC-020)
- ✅ Reset returns the FIFO to empty (TC-001)
