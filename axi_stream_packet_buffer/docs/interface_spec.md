# Interface Specification

APB-controlled AXI4-Stream packet buffer IP.

All signals are synchronous to `clk` / `PCLK` unless noted. Reset is active-low (`resetn` / `PRESETn`), sampled on the rising clock edge.

## 1. Clock and reset

| Signal   | Direction | Width | Description                       |
|----------|-----------|-------|-----------------------------------|
| `clk`    | Input     | 1     | Shared rising-edge clock          |
| `resetn` | Input     | 1     | Synchronous active-low reset      |

- `clk` and `PCLK` are connected to the same clock.
- `resetn` and `PRESETn` are connected to the same reset.
- All sequential state updates occur on `posedge clk`.
- When `resetn == 0` at a rising clock edge: occupancy is zero, pointers are zero, FIFO is empty, packet counters return to reset values, configuration registers return to reset defaults, interrupt status is cleared, output valid is deasserted.

## 2. AXI4-Stream input

| Signal          | Direction | Width | Description             |
|-----------------|-----------|-------|-------------------------|
| `s_axis_tdata`  | Input     | 32    | Input payload           |
| `s_axis_tkeep`  | Input     | 4     | Valid-byte indicators   |
| `s_axis_tlast`  | Input     | 1     | End-of-packet marker    |
| `s_axis_tvalid` | Input     | 1     | Input payload is valid  |
| `s_axis_tready` | Output    | 1     | DUT can accept input    |

### Input transfer rule

A transfer is accepted on a rising clock edge when both `TVALID` and `TREADY` are high:

```systemverilog
wire s_axis_transfer = s_axis_tvalid && s_axis_tready;
```

The DUT shall not store a beat when the handshake does not occur.

### Input stability rule

When the source asserts `TVALID` and the DUT deasserts `TREADY`, the source is responsible for keeping the payload and associated sideband fields stable until the transfer is accepted. The verification environment should check this source-side protocol rule.

## 3. AXI4-Stream output

| Signal          | Direction | Width | Description                 |
|-----------------|-----------|-------|-----------------------------|
| `m_axis_tdata`  | Output    | 32    | Output payload              |
| `m_axis_tkeep`  | Output    | 4     | Valid-byte indicators       |
| `m_axis_tlast`  | Output    | 1     | End-of-packet marker        |
| `m_axis_tvalid` | Output    | 1     | Output payload is valid     |
| `m_axis_tready` | Input     | 1     | Downstream can accept output|

### Output transfer rule

```systemverilog
wire m_axis_transfer = m_axis_tvalid && m_axis_tready;
```

The output data and sideband signals must remain stable while `m_axis_tvalid && !m_axis_tready`. Output valid must remain asserted until the transfer is accepted, unless reset is sampled.

## 4. APB3 control interface

| Signal    | Direction | Width | Description                           |
|-----------|-----------|-------|---------------------------------------|
| `PCLK`    | Input     | 1     | Shared clock; connected to `clk`      |
| `PRESETn` | Input     | 1     | Shared reset; connected to `resetn`   |
| `PADDR`   | Input     | 32    | Register address                      |
| `PSEL`    | Input     | 1     | Selects this APB slave                |
| `PENABLE` | Input     | 1     | Indicates access phase                |
| `PWRITE`  | Input     | 1     | 1 = write, 0 = read                   |
| `PWDATA`  | Input     | 32    | Write data                            |
| `PRDATA`  | Output    | 32    | Read data                             |
| `PREADY`  | Output    | 1     | Completes APB transfer                |
| `PSLVERR` | Output    | 1     | Indicates an APB error                |

### APB transfer phases

1. **Idle:** `PSEL=0`.
2. **Setup:** `PSEL=1`, `PENABLE=0`.
3. **Access:** `PSEL=1`, `PENABLE=1`.
4. Transfer completes on a rising edge where `PSEL`, `PENABLE`, and `PREADY` are all high.

The initial implementation may complete every valid access without wait states by asserting `PREADY` during the access phase. The APB verification agent should still support wait states if the DUT is extended later.

APB control and address signals must follow the protocol's stability requirements through the transfer.

## 5. Interrupt

| Signal | Direction | Width | Description                   |
|--------|-----------|-------|-------------------------------|
| `irq`  | Output    | 1     | Combined enabled interrupt status |

The initial interrupt source is the programmable almost-full condition. `irq` is the level status output derived from enabled status conditions.
