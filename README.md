# AXI4-Lite to Gray-Coded Async-FIFO Peripheral Subsystem

A 32-bit AMBA AXI4-Lite peripheral subsystem with dual-clock TX and RX asynchronous FIFOs, memory-mapped control/status registers (CSRs), synchronized resets, sticky error reporting, and a level-sensitive interrupt output.

Built in Verilog-2001 (RTL) and verified with self-checking SystemVerilog testbenches under both **Icarus Verilog 12.0** and **Verilator 5.032**, with **Verilator `-Wall`** lint checks and **Yosys 0.52** generic standard-cell synthesis.

---

## Architecture

```
                      aclk domain                   |              pclk domain
  +-----------------------------------------------+ | +----------------------------------+
  |                                               | | |                                  |
  |  AXI4-Lite   +----------------+   +--------+  | | |   +--------------------------+   |
  |  Master  <-->| axi4lite_slave |<->|  CSRs  |  | | |   |   TX Async FIFO (16x32)  |   |
  |  (32-bit)    | (decoupled AW/ |   | & IRQ  |--+-|-+-->|  wclk=aclk  -> rclk=pclk |--> tx_valid/ready/data
  |              |  W, B/R stalls)|   |        |  | | |   |  (Gray ptrs + 2-FF sync) |   |
  |              +----------------+   |        |  | | |   +--------------------------+   |
  |                                   |        |  | | |                                  |
  |  irq <----------------------------|        |  | | |   +--------------------------+   |
  |                                   |        |<-+-|-+---|   RX Async FIFO (16x32)  |<-- rx_valid/ready/data
  |                                   +--------+  | | |   |  wclk=pclk  -> rclk=aclk |   |
  |                                        |      | | |   |  (Gray ptrs + 2-FF sync) |   |
  |   aresetn + soft_rst -> [rst_sync] ----+      | | |   +--------------------------+   |
  |                                               | | |   presetn + soft_rst -> [rst_sync]
  |                                               | | |   CTRL.ENABLE --------> [cdc_sync]
  +-----------------------------------------------+ | +----------------------------------+
                                            CDC boundary
```


### RTL Modules (`rtl/`)
- **`cdc_sync.v`** — Parameterized multi-stage (default 2-FF) synchronizer (`cdc_sync`) and async-assert / sync-deassert active-low reset synchronizer (`rst_sync`).
- **`async_fifo.v`** — Parameterized dual-clock asynchronous FIFO (`DATA_WIDTH=32`, `ADDR_WIDTH=4`, depth 16) with binary and Gray-coded pointers, 2-FF pointer synchronization in both directions, registered `wfull`/`rempty` flags, first-word fall-through combinational `rdata`, and synchronized fill-level counts (`wlevel`, `rlevel`).
- **`axi4lite_slave.v`** — 32-bit AXI4-Lite slave interface supporting independent `AW` and `W` channel arrival (AW-first, W-first, simultaneous), `BREADY`/`RREADY` backpressure with stable registered responses, `WSTRB` byte enables, and `OKAY` (`2'b00`) / `SLVERR` (`2'b10`) responses. Ready outputs depend only on local flip-flops (no combinational `VALID -> READY` or `READY -> READY` paths).
- **`axi4lite_async_fifo_top.v`** — Integrates the AXI4-Lite slave, CSR block, TX/RX async FIFOs, domain reset synchronizers, `CTRL.ENABLE` CDC synchronizer, sticky W1C error flags, and interrupt logic.

---

## Register Map

All registers are 32-bit word-aligned byte offsets in the `aclk` domain. Unmapped addresses or illegal read/write accesses return `SLVERR` (`2'b10`).

| Offset | Register | Access | Reset | Fields |
| ------ | -------- | ------ | ----- | ------ |
| `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` `ENABLE` (gates peripheral stream handshakes); `[1]` `SOFT_RST` (write 1 for synchronized FIFO reset + clear sticky errors, auto-clears) |
| `0x04` | `STATUS` | RO / W1C | `0x0000_000A` | `[0]` `TX_FULL` (RO), `[1]` `TX_EMPTY` (RO), `[2]` `RX_FULL` (RO), `[3]` `RX_EMPTY` (RO), `[4]` `TX_OVERFLOW` (W1C), `[5]` `RX_UNDERFLOW` (W1C) |
| `0x08` | `FIFO_LEVEL` | RO | `0x0000_0000` | `[4:0]` `TX_LEVEL` (0–16, `aclk` domain), `[20:16]` `RX_LEVEL` (0–16, `aclk` domain) |
| `0x0C` | `INT_EN` | RW | `0x0000_0000` | `[0]` `RX_NOT_EMPTY_IE`, `[1]` `TX_EMPTY_IE`, `[2]` `TX_OVERFLOW_IE`, `[3]` `RX_UNDERFLOW_IE` |
| `0x10` | `INT_STATUS` | RO | `0x0000_0002` | Raw pending bits matching `INT_EN` (`irq = |(INT_STATUS & INT_EN)`) |
| `0x14` | `TX_DATA` | WO | `0x0000_0000` | Push 32-bit word into TX FIFO; write when full returns `SLVERR` and sets `TX_OVERFLOW`; read returns `SLVERR` |
| `0x18` | `RX_DATA` | RO | `0x0000_0000` | Pop 32-bit word from RX FIFO; read when empty returns `SLVERR` and sets `RX_UNDERFLOW`; write returns `SLVERR` |
| `0x1C` | `SCRATCH` | RW | `0x0000_0000` | 32-bit RW register with full `WSTRB[3:0]` byte-enable support |
| `0x20` | `VERSION` | RO | `0x0001_0000` | IP version `v1.0`; write returns `SLVERR` |

---

## CDC Design Notes

- **Gray-coded pointers:** Read and write pointers are `ADDR_WIDTH + 1` bits wide (5 bits for depth 16) so only one bit changes per increment across the 2-FF synchronizers.
- **No unsynchronized cross-domain status reads:** In `STATUS` and `INT_STATUS` (`aclk` domain), `TX_FULL` and `RX_EMPTY` come from native `aclk`-side flags, while `TX_EMPTY` (`tx_wlevel == 0`) and `RX_FULL` (`rx_rlevel == 16`) are derived from the synchronized pointers already in the `aclk` domain.
- **Soft reset isolation:** `CTRL.SOFT_RST` asserts a 3-cycle active-low reset pulse into both `rst_sync` blocks to reset the TX/RX FIFOs cleanly without resetting the AXI4-Lite slave itself, so the AXI write response (`BVALID`/`BRESP`) always completes cleanly.

---

## Verified Results

All results below are from actual tool runs via `./run.sh all`.

### Simulation & Assertions

| Testbench | Simulator | Checks Passed | Failed | Assertion Checks | Functional Coverage |
| --------- | --------- | ------------- | ------ | ---------------- | ------------------- |
| `tb_async_fifo` | Icarus Verilog 12.0 | 726 | 0 | 3,330 | — |
| `tb_async_fifo` | Verilator 5.032 | 726 | 0 | 3,327 | — |
| `tb_axi4lite_subsystem` | Icarus Verilog 12.0 | 943 | 0 | 6,606 | 24 / 24 bins (100%) |
| `tb_axi4lite_subsystem` | Verilator 5.032 | 943 | 0 | 6,627 | 24 / 24 bins (100%) |

Clock ratios verified in randomized traffic:
- Fast-to-slow: `100 MHz aclk` / `~37 MHz pclk`
- Slow-to-fast: `40 MHz aclk` / `~114 MHz pclk`
- Same-clock: `100 MHz aclk` / `100 MHz pclk`

Functional coverage bins hit (`24/24`):
- **AXI4-Lite handshakes:** simultaneous `AW+W`, `AW`-before-`W`, `W`-before-`AW`, `BREADY` stall, `RREADY` stall
- **Clock ratios:** fast-to-slow, slow-to-fast, same-clock
- **FIFO states:** `TX_FULL`, `TX_EMPTY`, `RX_FULL`, `RX_EMPTY`, `SOFT_RST`
- **`WSTRB` masks:** full word (`4'b1111`), single byte (`4'b0001`), half-word (`4'b1100`), zero (`4'b0000`)
- **Error responses (`SLVERR`):** unmapped address, RO/WO violation, TX overflow, RX underflow
- **Interrupts & W1C:** `irq` assertion, `irq` clearing, W1C flag clearing

### Lint & Synthesis

- **Verilator Lint (`verilator --lint-only -Wall`):** 0 warnings, 0 errors across all 4 RTL files.
- **Yosys 0.52 (`synth -top axi4lite_async_fifo_top`):**
  - Total cells: **2,920**
  - Total flip-flops: **1,233** (1,024 `$_DFFE_PP_` for the two 16x32 FIFO arrays + 209 control/pointer/sync/CSR FFs)
  - Inferred latches (`$dlatch`): **0**
  - Full synthesis report saved in [`results/yosys_stat.txt`](results/yosys_stat.txt).

---


---

## SystemVerilog SVA and Constrained-Random Verification

The original Verilog-2001 RTL and the two existing testbenches are unchanged. A separate verification layer lives in `sv_verif/` and runs under **Verilator 5.055** with `--assert --timing`.

- **`sv_verif/axi4lite_sva_checker.sv`** — assertion checker instantiated by the new testbench. It checks:
  - `AWVALID`/`AWADDR`, `WVALID`/`WDATA`/`WSTRB`, `BVALID`/`BRESP`, `ARVALID`/`ARADDR`, and `RVALID`/`RDATA`/`RRESP` stay stable while `VALID` is high and `READY` is low
  - `BVALID` and `RVALID` are low while `aresetn` is low
  - `BRESP` and `RRESP` are only `OKAY` (`2'b00`) or `SLVERR` (`2'b10`)
  - no write into a full TX or RX FIFO, and no read from an empty TX or RX FIFO
  - AXI handshake outputs and `irq` are not X after reset
- **`sv_verif/tb_axi4lite_sv_random.sv`** — constrained-random testbench. An `axi_txn` class uses `rand` fields and constraints for read/write choice, address, data, `WSTRB`, AW/W order and skew, `BREADY`/`RREADY` delay, and idle gaps. A scoreboard checks write responses, read responses, `SCRATCH`, `VERSION`, `INT_EN`, `CTRL.ENABLE`, sticky `STATUS` error bits, and the order of words leaving the TX FIFO and read back from the RX FIFO.

### Measured results (`./run.sh sv`, seed 1)

| Check | Result |
| ----- | ------ |
| `tb_axi4lite_sv_random` scoreboard | **1833 passed, 0 failed** |
| SVA checker failures | **0** |
| Assertion groups exercised | **13 / 13** |
| Functional coverage | **28 / 28 bins** |
| Traffic | 808 writes, 510 reads |
| Random transactions | 400 at each of 3 clock ratios (100 MHz / ~37 MHz, 40 MHz / ~114 MHz, 100 MHz / 100 MHz) |

Assertion hit counts (cycles in which that check was exercised):

| Check group | Hits |
| ----------- | ---- |
| AW stall | 6 |
| W stall | 4 |
| B stall | 2227 |
| AR stall | 4 |
| R stall | 1414 |
| Reset entries | 1 |
| BRESP legal | 3035 |
| RRESP legal | 1924 |
| TX full | 2882 |
| TX empty | 1101 |
| RX full | 13247 |
| RX empty | 1103 |
| Known outputs | 11527 |

Negative runs confirm the checker is live:

- `+fault_aw_addr` changes `AWADDR` while `AWVALID` waits for `AWREADY`. The run stops on `a_awaddr_stable`.
- `+fault_w_drop` drops `WVALID` while `WVALID` waits for `WREADY`. The run stops on `a_wvalid_stable`.

Functional coverage bins hit (`28/28`): simultaneous AW+W, AW before W, W before AW, BREADY stall, RREADY stall, AW held while B is pending, TX full, TX empty, RX full, RX empty, TX wraparound, RX wraparound, soft reset, unmapped write `SLVERR`, unmapped read `SLVERR`, RO/WO `SLVERR`, TX overflow, RX underflow, IRQ set, IRQ clear, W1C, `WSTRB` full/byte/half/zero, and the three clock ratios.

Lint:

- RTL `verilator --lint-only -Wall` with Verilator 5.032: **0 warnings**.
- RTL + `sv_verif/` with Verilator 5.055 `-Wall -Wno-SYNCASYNCNET`: **0 warnings**. The two `SYNCASYNCNET` messages come from the existing reset synchronizer in `rtl/cdc_sync.v` when it is linted together with the testbench, and Verilator 5.055 also reports them on the RTL alone. Verilator 5.032 does not.

Yosys on this machine is 0.70 and reports **2830** cells and **0** latches for the unchanged RTL. The checked-in `results/yosys_stat.txt` is the earlier Yosys 0.52 report (**2920** cells, **0** latches) and was left as committed.

### How to run the SystemVerilog suite

```bash
./run.sh sv    # Verilator 5.055: SVA checker + constrained-random testbench + two negative checks
```

Terminal output of `./run.sh sv`: scoreboard 1833 passed, 0 failed, 13/13 assertion groups exercised, 28/28 coverage bins, and both injected protocol violations caught.

![Terminal output of ./run.sh sv](docs/images/sv_random_terminal.png)

GTKWave capture of `results/axi4lite_sv_random.vcd` during randomized traffic. `AWVALID` and `WVALID` arrive with different skew, and `BREADY`/`RREADY` stay low while the corresponding response is valid.

![GTKWave: randomized AXI4-Lite AW/W skew and BREADY/RREADY backpressure](docs/images/sv_random_waveform.png)

## How to Run

### Linux / WSL (Icarus Verilog + Verilator + Yosys)
```bash
./run.sh all     # Run Verilator lint, Icarus & Verilator tests, and Yosys synthesis
./run.sh lint    # Verilator --lint-only -Wall
./run.sh test    # Both testbenches (generates results/axi4lite_cdc.vcd)
./run.sh sv      # SystemVerilog SVA checker and constrained-random testbench
./run.sh synth   # Yosys synthesis + zero-latch check
```

### Windows PowerShell (Icarus Verilog 12.0)
```powershell
.\run.ps1 test
```

### Waveforms

GTKWave screenshots of `results/axi4lite_cdc.vcd` (bus values shown in hex).

AXI4-Lite writes into `TX_DATA`, the data crossing the TX async FIFO into `pclk`, the peripheral loopback, and the same words read back through the RX async FIFO. The TX FIFO write pointer `wgray` steps through Gray values (`0, 1, 3, 2, 6`), one bit at a time.

![GTKWave: AXI4-Lite write crossing the TX async FIFO and returning through the RX async FIFO](docs/images/cdc_waveform.png)

TX FIFO filling to full (`tx_wlevel = 16`, `tx_wfull = 1`). A further `TX_DATA` write is rejected with `s_axi_bresp = 2` (`SLVERR`) and sets `tx_overflow`. A read of an empty `RX_DATA` returns `s_axi_rresp = 2` and sets `rx_underflow`. `irq` asserts while an enabled interrupt is pending, and `soft_rst_active` shows the soft-reset pulse that clears the FIFO.

![GTKWave: TX FIFO full, SLVERR responses, irq and soft reset](docs/images/fifo_full_empty_waveform.png)

### Test Run

Terminal output of `./run.sh all`: Verilator lint (0 warnings), both testbenches under Icarus Verilog and Verilator (0 failed, 24/24 coverage bins), and Yosys synthesis (0 latches).

![Terminal output of ./run.sh all](docs/images/test_summary.png)

### Viewing Waveforms
Open `results/axi4lite_cdc.vcd` in GTKWave to inspect AXI4-Lite write/read handshakes, `BREADY`/`RREADY` stalls, Gray pointer synchronization, and TX/RX data crossing between `aclk` and `pclk`.
