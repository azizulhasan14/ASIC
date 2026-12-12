# Register Map

The initial register map uses word-aligned addresses.

| Offset | Register                | Access | Reset value   | Description                          |
|--------|-------------------------|--------|---------------|--------------------------------------|
| `0x00` | `CONTROL`               | RW     | `0x00000000`  | Enable and soft-control bits         |
| `0x04` | `STATUS`                | RO     | `0x00000001`  | FIFO and operational status          |
| `0x08` | `FIFO_LEVEL`            | RO     | `0x00000000`  | Current occupancy                    |
| `0x0C` | `ALMOST_FULL_THRESHOLD` | RW     | `0x0000000C`  | Almost-full threshold                |
| `0x10` | `IRQ_ENABLE`            | RW     | `0x00000000`  | Interrupt source enable              |
| `0x14` | `IRQ_STATUS`            | RW1C   | `0x00000000`  | Interrupt status, write-one-to-clear |
| `0x18` | `PACKET_IN_COUNT`       | RO     | `0x00000000`  | Accepted input packet boundaries     |
| `0x1C` | `PACKET_OUT_COUNT`      | RO     | `0x00000000`  | Transmitted output packet boundaries |
| `0x20` | `IP_VERSION`            | RO     | `0x00010000`  | Project-defined version identifier   |

The reset values and bit definitions below are a starting proposal and must be frozen in D1 before RTL implementation.

## 1. CONTROL (`0x00`)

| Bit  | Name         | Access            | Description                          |
|------|--------------|-------------------|--------------------------------------|
| 0    | `ENABLE`     | RW                | Enables normal streaming operation   |
| 1    | `SOFT_RESET` | WO/self-clearing  | Requests a documented internal reset operation |
| 31:2 | Reserved     | RO/ignored        | Read as zero; writes ignored         |

The interaction between soft reset and the external reset must be specified. The initial implementation may omit soft reset if it would complicate the first version; if omitted, the register map must be revised rather than exposing a nonfunctional bit.

## 2. STATUS (`0x04`)

| Bit  | Name           | Access | Description               |
|------|----------------|--------|---------------------------|
| 0    | `EMPTY`        | RO     | FIFO empty                |
| 1    | `FULL`         | RO     | FIFO full                 |
| 2    | `ALMOST_FULL`  | RO     | Threshold reached         |
| 3    | `ENABLED`      | RO     | Operational enable state  |
| 31:4 | Reserved       | RO     | Read as zero              |

## 3. FIFO_LEVEL (`0x08`)

Returns current FIFO occupancy in the least significant bits. Reserved upper bits read as zero.

## 4. ALMOST_FULL_THRESHOLD (`0x0C`)

Stores the programmable threshold. Legal values are 1 through FIFO depth. The behavior for illegal writes must be selected and tested.

## 5. IRQ_ENABLE (`0x10`)

Bit 0 enables the almost-full interrupt source. Other bits are reserved in the first version.

## 6. IRQ_STATUS (`0x14`)

Bit 0 represents the almost-full interrupt status.

This register uses write-one-to-clear behavior:

- Write `1` to bit 0 to clear the status.
- Write `0` to bit 0 to leave the status unchanged.
- Reading returns the current status.

The exact set-versus-clear priority when an interrupt event and clear occur on the same clock edge must be specified. The recommended policy is that a new event takes priority over a simultaneous software clear so an event is not silently lost.

## 7. Packet counters

`PACKET_IN_COUNT` and `PACKET_OUT_COUNT` are read-only counters. Their width and wrap behavior must be defined in RTL and documentation. The first version may use 32-bit counters with natural unsigned wraparound.
