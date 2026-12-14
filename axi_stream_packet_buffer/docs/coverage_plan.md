# Coverage Plan

Functional coverage measures which meaningful scenarios have occurred. The goal is coverage closure for planned bins, not an arbitrary percentage.

## 1. Coverage philosophy

- Prefer bins tied directly to specification corner cases.
- Ensure each required directed test maps to at least one coverage bin.
- Use cross coverage sparingly for interactions that can realistically hide bugs (e.g., occupancy × stall conditions).

## 2. Suggested coverage bins

### 2.1 FIFO occupancy coverage

Suggested bins:

| Bin       | Occupancy range |
|-----------|-------------------|
| Empty     | 0                 |
| Low       | 1--4              |
| Medium    | 5--11             |
| Near full | 12--15            |
| Full      | 16                |

### 2.2 Handshake coverage

Cover these conditions:

- `s_axis_tvalid && s_axis_tready` (input beat accepted)
- `s_axis_tvalid && !s_axis_tready` (input valid while stalled)
- `m_axis_tvalid && m_axis_tready` (output beat accepted)
- `m_axis_tvalid && !m_axis_tready` (output valid while stalled)
- Input and output accepted in the same cycle
- Input idle while output active
- Output idle while input active

### 2.3 Packet coverage

Cover:

- Single-beat packet
- Two-beat packet
- Medium packet
- Packet spanning many FIFO entries
- Back-to-back packets
- Packet with partial final beat (exercising `TKEEP` patterns)
- Packet transmission under backpressure
- Packets that end on the boundary where FIFO occupancy changes (near full / empty)

### 2.4 APB coverage

Cover:

- Read each implemented register.
- Write each writable register.
- Attempt a write to a read-only register (expected policy behavior).
- Invalid address accesses.
- Interrupt enable and disable.
- Almost-full threshold minimum, typical, and maximum legal values.
- Threshold invalid programmed values behavior (expected documented policy).

### 2.5 Cross coverage

Useful crosses include:

- FIFO occupancy × push/pop operation
- FIFO occupancy × output backpressure condition
- Packet length × backpressure condition
- `TKEEP` pattern class × `TLAST` occurrence
- APB operation × register type
- Threshold configuration × interrupt status

## 3. Coverage closure criteria

A release candidate should require:

- Every planned functional coverage bin hit or explicitly waived.
- Every required directed test passing.
- No unexplained assertion failures.
- No unexplained scoreboard mismatches.
- All waivers documented with rationale.
- Regression seeds recorded.

## 4. Notes on implementation

- Coverage collection should sample on the appropriate clock edge where handshake acceptance is determined.
- Ensure resets correctly initialize coverage bins or use `disable iff (!resetn)` style semantics so that reset cycles do not pollute results.
- For cross coverage, only form meaningful crosses when both operands are valid (e.g., only sample a push/pop cross on cycles where push/pop is actually accepted/occurred).
