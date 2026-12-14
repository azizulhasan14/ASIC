# Verification Plan

## 1. Verification philosophy

Use a layered strategy:

1. **Lint and elaboration:** Catch syntax, width, and structural problems early.
2. **Directed simulation:** Verify individual features and known corner cases.
3. **Self-checking testbench:** Compare DUT behavior against an independent expected model.
4. **Assertions:** Check protocol and internal invariants continuously.
5. **Constrained-random testing:** Explore combinations not covered by hand-written scenarios.
6. **Functional coverage:** Measure which meaningful scenarios have occurred.
7. **Regression automation:** Re-run tests with controlled seeds and collect results.
8. **Bug injection:** Demonstrate that the verification environment detects known faults.

Passing a test is not proof that a design is correct. Confidence comes from multiple independent forms of evidence.

## 2. Verification components

The initial non-UVM environment should be organized so that it can evolve into UVM.

| Component                  | Responsibility                                    |
|----------------------------|---------------------------------------------------|
| Clock/reset generator      | Generate clock and reset sequences                |
| AXI-Stream source driver   | Generate input stream traffic                     |
| AXI-Stream sink driver     | Apply output ready/backpressure                   |
| APB driver                 | Perform register reads and writes                 |
| AXI-Stream input monitor   | Observe accepted input transfers                  |
| AXI-Stream output monitor  | Observe accepted output transfers                 |
| APB monitor                | Observe APB transfers                             |
| Reference model            | Predict expected stream behavior                  |
| Scoreboard                 | Compare observed output to expected transactions  |
| Coverage collector         | Sample functional scenarios                       |
| Assertions                 | Check protocol and design invariants              |
| Test controller            | Select and execute scenarios                      |

## 3. Transaction model

An AXI-Stream beat transaction should contain:

```systemverilog
class axis_transaction;
    rand bit [31:0] tdata;
    rand bit [3:0]  tkeep;
    rand bit        tlast;

    // Add constraints and utility methods as the
    // verification environment develops.
endclass
```

The transaction class is an abstraction for testbench stimulus and observation. It is not the hardware interface itself.

## 4. Reference model

The reference model must be independent of the DUT's internal pointers and memory implementation.

Conceptually, it maintains an expected queue of accepted input transactions:

```python
expected_queue = []

# On accepted input transfer:
expected_queue.append((data, keep, last))

# On accepted output transfer:
expected = expected_queue.pop(0)
```

The actual implementation may be written in SystemVerilog for the UVM environment. A Python reference model can be added as an independent cross-check or used in a separate cocotb environment.

The scoreboard should compare:

- Data.
- TKEEP.
- TLAST.
- Ordering.
- Missing transactions.
- Unexpected transactions.
- Final queue state after the test drains the DUT.

The reference model must not duplicate the DUT's pointer logic. Otherwise, the same implementation bug could appear in both and escape detection.

## 5. Directed test plan

| Test ID | Scenario                  | Expected result                                    |
|---------|---------------------------|----------------------------------------------------|
| TC-001  | Reset from idle           | All reset values correct                           |
| TC-002  | One-beat packet           | One correct output beat                            |
| TC-003  | Multi-beat packet         | Correct order and TLAST                            |
| TC-004  | Multiple packets          | No packet interleaving or reordering               |
| TC-005  | Fill FIFO                 | Occupancy reaches depth; input backpressure        |
| TC-006  | Drain FIFO                | Occupancy returns to zero                          |
| TC-007  | Read while empty          | No output transfer                                 |
| TC-008  | Write while full          | No input transfer under initial policy             |
| TC-009  | Simultaneous read/write   | Occupancy holds; data integrity maintained         |
| TC-010  | Output stalled            | Output payload remains stable                      |
| TC-011  | Input source stalled      | Source holds valid payload stable                  |
| TC-012  | Partial TKEEP             | TKEEP preserved                                    |
| TC-013  | APB register write/read   | Correct register behavior                          |
| TC-014  | Invalid APB address       | Documented error response                          |
| TC-015  | Almost-full threshold     | Status changes at expected occupancy               |
| TC-016  | Interrupt enable/disable  | IRQ follows status and enable                      |
| TC-017  | IRQ write-one-to-clear    | Status clears according to priority policy         |
| TC-018  | Reset during traffic      | Reset recovery matches specification               |
| TC-019  | Long randomized stream    | No loss, duplication, or reordering                |
| TC-020  | Repeated fill/drain cycles| Correct wraparound and occupancy                  |

## 6. Constrained-random scenarios

Randomization should be controlled and reproducible.

Stimulus dimensions:

- Input valid duty cycle.
- Output ready duty cycle.
- Packet length.
- Number of packets.
- TKEEP pattern.
- Gaps between packets.
- APB access timing.
- Threshold configuration.
- Reset timing, constrained to legal test windows.

Random tests should include directed constraints to target important boundaries rather than relying on unconstrained randomness.

Every failing randomized test must record its seed and enough context to reproduce the failure.

## 7. SystemVerilog Assertions

Assertions should be introduced as the RTL and interfaces stabilize.

The examples below are conceptual starting points. Signal names, sampling details, reset disable behavior, and tool support must be checked in the final implementation.

### 7.1 Output stability under backpressure

If the output is valid but the receiver is not ready, the output payload and sideband information must remain stable on the next sampled cycle.

```systemverilog
property p_output_stable_when_stalled;
    @(posedge clk) disable iff (!resetn)
    (m_axis_tvalid && !m_axis_tready)
    |=> (m_axis_tvalid &&
         $stable({m_axis_tdata, m_axis_tkeep, m_axis_tlast}));
endproperty

assert property (p_output_stable_when_stalled);
```

Because reset is synchronous in this project, the final assertion reset-disable strategy should be reviewed carefully. The property must not accidentally mask or misinterpret a reset transition.

### 7.2 Occupancy bounds

```systemverilog
property p_occupancy_in_range;
    @(posedge clk) disable iff (!resetn)
    occupancy <= DEPTH;
endproperty

assert property (p_occupancy_in_range);
```

Also consider checking that occupancy never becomes negative. Since occupancy is unsigned, underflow must be prevented by the control logic and checked through transition properties or a reference model.

### 7.3 Empty and full consistency

```systemverilog
assert property (@(posedge clk) disable iff (!resetn)
    empty == (occupancy == 0));

assert property (@(posedge clk) disable iff (!resetn)
    full == (occupancy == DEPTH));
```

### 7.4 No accepted read when empty

Check that the DUT never performs an internal pop when the FIFO is empty under the specified pre-edge semantics.

### 7.5 APB protocol checks

Add checks for:

- Setup phase preceding access phase.
- Address and control stability during wait states.
- Transfer completion only in access phase with `PREADY`.
- Correct response behavior on invalid addresses.

### 7.6 Assertion evidence

For each assertion, document:

- Assertion ID.
- Requirement ID.
- Property description.
- Source file and line.
- Whether it passed in regression.
- Whether a deliberate bug caused it to fail.

## 8. Coverage

The detailed functional coverage plan (occupancy bins, handshake, packet, APB, cross coverage, and closure criteria) is maintained in [coverage_plan.md](coverage_plan.md).

## 9. Simulation workflow

The normal development loop should be:

```text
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
