# AXI4-Stream Datapath Verification Results

## Scope

The D3 wrapper instantiates the D2 FIFO directly. The FIFO owns all ready/valid decisions, FWFT behavior, storage, and full/empty boundary semantics; the wrapper adds no handshake logic.

## Run

From `sim/`:

```sh
make clean && make sim && make axis_sim
```

## Results

| Check | Result | Evidence |
|-------|--------|----------|
| D2 FIFO regression | PASS | 14 tests passed, 0 failed; Verilator 5.032 |
| D3 AXI datapath regression | PASS | `D3 AXI datapath PASS (DEPTH=16)`; Verilator 5.032 |
| D3 non-power-of-two smoke test | PASS | `D3 AXI datapath PASS (DEPTH=5)`; Verilator 5.032 |

The D3 test checks reset, empty and full boundary semantics, output stability under backpressure, data/`TKEEP`/`TLAST` order and preservation, and deterministic mixed traffic with a handshake-driven reference queue. The queue is updated only from interface handshakes.

## Notes

- The existing D2 run emitted its existing TC-009 warning that it observed zero same-cycle read/write handshakes; that test still reported PASS. The D3 wrapper does not alter the FIFO behavior.
- No APB, UVM, SVA, or functional coverage collection is included in D3 verification.
