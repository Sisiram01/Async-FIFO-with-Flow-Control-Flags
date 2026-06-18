# cdc_fifo — Asynchronous FIFO with Flow-Control Flags

![SystemVerilog](https://img.shields.io/badge/language-SystemVerilog-orange.svg)
![Status](https://img.shields.io/badge/status-Verified%20in%20Vivado-green.svg)
![Tests](https://img.shields.io/badge/tests-18%2F18%20passing-brightgreen.svg)

A parameterizable asynchronous FIFO for safe clock domain crossing (CDC), with Gray-coded pointers, multi-stage synchronizers, and configurable almost-full/almost-empty flow-control flags. Verified with an 18-test self-checking testbench (scoreboard + SystemVerilog Assertions) plus a dedicated threshold-configurability testbench, both run in Vivado's `xsim`.

## Design Technique

The core CDC-safety technique — Gray-coded pointers, dual-stage synchronizers, and the top-two-bit-inverted comparison for full detection — follows the well-established methodology from Clifford Cummings' widely-cited papers on asynchronous FIFO design. The implementation, module structure, and naming here are original.

## Architecture

```
                    ┌───────────────────────────────────────────┐
                    │                 cdc_fifo                  │
                    │                                            │
  wr_clk ──────────▶│  ┌────────────┐          ┌──────────────┐ │
  wr_rst_n ────────▶│  │write_ctrl  │  Gray ptr │  sync2ff     │ │◀── rd_clk
  wr_req ──────────▶│  │(ptr, full, │─────────▶│(rd→wr domain)│ │    rd_rst_n
  wr_data ─────────▶│  │almost_full)│          └──────────────┘ │
                    │  └─────┬──────┘                            │
                    │        │ wr_addr                           │
                    │        ▼                                   │
                    │  ┌────────────┐                            │
                    │  │  dp_ram    │                            │
                    │  └─────┬──────┘                            │
                    │        │ rd_addr                           │
                    │        ▼                                   │
                    │  ┌────────────┐          ┌──────────────┐ │
                    │  │read_ctrl   │  Gray ptr │  sync2ff     │ │
                    │  │(ptr, empty,│◀─────────│(wr→rd domain)│ │
                    │  │almost_empty)│          └──────────────┘ │
                    │  └────────────┘                            │
                    └───────────────────────────────────────────┘
```

**Key design choice:** rather than two near-identical direction-specific synchronizer modules, `sync2ff` is a single generic N-stage synchronizer instantiated twice — once per crossing direction. This keeps the CDC-critical logic in one place instead of duplicated.

## Module Hierarchy

```
cdc_fifo (top)
├── write_ctrl   - write pointer, full flag, almost-full flag
├── read_ctrl    - read pointer, empty flag, almost-empty flag
├── sync2ff      - generic multi-stage synchronizer (instantiated x2)
└── dp_ram       - dual-port memory (write-enable qualified by the caller)
```

## Parameters

| Parameter     | Default        | Description                                   |
|---------------|----------------|------------------------------------------------|
| `WIDTH`       | 8              | Data bus width (bits)                          |
| `DEPTH_LOG2`  | 4              | Address width (FIFO depth = `2^DEPTH_LOG2`)    |
| `SYNC_DEPTH`  | 2              | Synchronizer flip-flop stages                  |
| `AF_THRESH`   | `DEPTH - 2`    | Occupancy at/above which `fifo_almost_full` asserts |
| `AE_THRESH`   | 2              | Occupancy at/below which `fifo_almost_empty` asserts |

## Interface

### Write domain
| Signal | Dir | Width | Description |
|---|---|---|---|
| `wr_clk` | in | 1 | Write clock |
| `wr_rst_n` | in | 1 | Write domain reset, active low |
| `wr_req` | in | 1 | Write request |
| `wr_data` | in | `WIDTH` | Write data |
| `fifo_full` | out | 1 | Full flag |
| `fifo_almost_full` | out | 1 | Early-warning flag |
| `wr_ptr_dbg` | out | `DEPTH_LOG2+1` | Write pointer (debug) |

### Read domain
| Signal | Dir | Width | Description |
|---|---|---|---|
| `rd_clk` | in | 1 | Read clock |
| `rd_rst_n` | in | 1 | Read domain reset, active low |
| `rd_req` | in | 1 | Read request |
| `rd_data` | out | `WIDTH` | Read data |
| `fifo_empty` | out | 1 | Empty flag |
| `fifo_almost_empty` | out | 1 | Early-warning flag |
| `rd_ptr_dbg` | out | `DEPTH_LOG2+1` | Read pointer (debug) |

## Usage

```systemverilog
cdc_fifo #(
    .WIDTH     (8),
    .DEPTH_LOG2(4),
    .SYNC_DEPTH(2),
    .AF_THRESH (14),
    .AE_THRESH (2)
) u_fifo (
    .wr_clk(write_clk), .wr_rst_n(write_rst_n),
    .wr_req(write_en),  .wr_data(write_data),
    .fifo_full(full),   .fifo_almost_full(almost_full), .wr_ptr_dbg(),

    .rd_clk(read_clk),  .rd_rst_n(read_rst_n),
    .rd_req(read_en),   .rd_data(read_data),
    .fifo_empty(empty), .fifo_almost_empty(almost_empty), .rd_ptr_dbg()
);
```

## Verification

18-test self-checking testbench (`sim/cdc_fifo_tb.sv`): basic read/write, fill/empty, full/empty flags, wraparound, randomized read/write, back-to-back operations, fast/slow clock ratio combinations, burst operations, corner-case data patterns, a randomized stress test, almost-full/almost-empty flag verification, and five directed reset/CDC corner-case tests (reset with data present, independent domain reset, asymmetric domain reset, simultaneous read/write at both the full and empty boundaries).

A real-time scoreboard checks every read against a reference queue populated at write time. Four SystemVerilog Assertions run continuously: write/read pointers must not advance while full/empty, and both flags must be correctly initialized immediately after each domain's reset releases.

A separate testbench (`sim/cdc_fifo_threshold_tb.sv`) instantiates two FIFOs with different `AF_THRESH` values sharing the same write stimulus, confirming the threshold is a genuine, independently-configurable parameter rather than a fixed trip point.

**Result: 18/18 tests passing, 0 scoreboard mismatches, 0 assertion failures — verified running in Vivado `xsim`.**

### Running it

```tcl
cd cdc_fifo_vivado
source scripts/create_and_sim.tcl
```
or command-line only:
```bash
bash scripts/run_sim.sh
```

For the threshold test, add it as a second simulation fileset:
```tcl
create_fileset -simset sim_2
add_files -fileset sim_2 -norecurse ./sim/cdc_fifo_threshold_tb.sv
set_property top cdc_fifo_threshold_tb [get_filesets sim_2]
set_property top_lib xil_defaultlib [get_filesets sim_2]
set_property -name {xsim.simulate.runtime} -value {2us} -objects [get_filesets sim_2]
launch_simulation -simset sim_2 -mode behavioral
```

## Requirements

- Vivado (any edition, including free WebPACK) for the `xsim` simulator — no FPGA board, synthesis, or bitstream needed for anything in this repo.

## File Structure

```
cdc_fifo_vivado/
├── rtl/
│   ├── cdc_fifo.sv       # Top-level
│   ├── write_ctrl.sv     # Write pointer + full + almost-full
│   ├── read_ctrl.sv      # Read pointer + empty + almost-empty
│   ├── sync2ff.sv         # Generic CDC synchronizer
│   └── dp_ram.sv          # Dual-port memory
├── sim/
│   ├── cdc_fifo_tb.sv               # Main 18-test testbench
│   └── cdc_fifo_threshold_tb.sv     # Threshold configurability testbench
└── scripts/
    ├── create_and_sim.tcl
    └── run_sim.sh
```
