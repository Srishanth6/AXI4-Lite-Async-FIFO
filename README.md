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
| `0x00` | `CTRL` | RW | `0x0000_0001` | `[0]` `ENABLE` (gates peripheral stream handshakes); `[1]` `SOFT_RST` (write 1 to start a handshake FIFO reset and clear sticky errors; reads back 1 while that reset is still busy, then 0) |
| `0x04` | `STATUS` | RO / W1C | `0x0000_000A` | `[0]` `TX_FULL` (RO), `[1]` `TX_EMPTY` (RO), `[2]` `RX_FULL` (RO), `[3]` `RX_EMPTY` (RO), `[4]` `TX_OVERFLOW` (W1C), `[5]` `RX_UNDERFLOW` (W1C) |
| `0x08` | `FIFO_LEVEL` | RO | `0x0000_0000` | `[4:0]` `TX_LEVEL` (0–16, `aclk` domain), `[20:16]` `RX_LEVEL` (0–16, `aclk` domain) |
| `0x0C` | `INT_EN` | RW | `0x0000_0000` | `[0]` `RX_NOT_EMPTY_IE`, `[1]` `TX_EMPTY_IE`, `[2]` `TX_OVERFLOW_IE`, `[3]` `RX_UNDERFLOW_IE` |
| `0x10` | `INT_STATUS` | RO | `0x0000_0002` | Raw pending bits matching `INT_EN` (`irq = |(INT_STATUS & INT_EN)`) |
| `0x14` | `TX_DATA` | WO | `0x0000_0000` | Push one 32-bit word into the TX FIFO. The write must be a full word (`WSTRB == 4'b1111`); a partial `WSTRB` returns `SLVERR` and does not push or set `TX_OVERFLOW`. A full-word write when the FIFO is full returns `SLVERR` and sets `TX_OVERFLOW`. Read returns `SLVERR` |
| `0x18` | `RX_DATA` | RO | `0x0000_0000` | Pop 32-bit word from RX FIFO; read when empty returns `SLVERR` and sets `RX_UNDERFLOW`; write returns `SLVERR` |
| `0x1C` | `SCRATCH` | RW | `0x0000_0000` | 32-bit RW register with full `WSTRB[3:0]` byte-enable support |
| `0x20` | `VERSION` | RO | `0x0001_0000` | IP version `v1.0`; write returns `SLVERR` |

---

## CDC Design Notes

- **Gray-coded pointers:** Read and write pointers are `ADDR_WIDTH + 1` bits wide (5 bits for depth 16) so only one bit changes per increment across the 2-FF synchronizers.
- **No unsynchronized cross-domain status reads:** In `STATUS` and `INT_STATUS` (`aclk` domain), `TX_FULL` and `RX_EMPTY` come from native `aclk`-side flags, while `TX_EMPTY` (`tx_wlevel == 0`) and `RX_FULL` (`rx_rlevel == 16`) are derived from the synchronized pointers already in the `aclk` domain.
- **Soft reset handshake:** `CTRL.SOFT_RST` is a write-1 pulse, but the reset itself is a four-phase level handshake between `aclk` and `pclk`, so it does not depend on a fixed pulse width or on the two clocks being close in frequency.
  1. `aclk` raises a request level and holds the `aclk`-side FIFO reset. `CTRL[1]` reads back 1 while this is busy.
  2. The request crosses into `pclk` through a 2-FF synchronizer. `pclk` holds its FIFO reset and, after two `pclk` cycles, raises an acknowledge level.
  3. The acknowledge crosses back into `aclk` through a 2-FF synchronizer. `aclk` then drops the request, but keeps its own FIFO reset asserted.
  4. `pclk` sees the request drop, releases its FIFO reset, and drops the acknowledge.
  5. `aclk` sees the acknowledge return low and only then releases its FIFO reset and clears the busy bit.
- **Gray-pointer timing constraints:** [`constraints/gray_pointer_cdc.xdc`](constraints/gray_pointer_cdc.xdc) is a Vivado XDC fragment for the four Gray-pointer crossings (`u_tx_fifo` and `u_rx_fifo`, `wgray` into `u_sync_w2r` and `rgray` into `u_sync_r2w`). It applies `set_max_delay -datapath_only` and `set_bus_skew` from each source Gray-pointer register to the first synchronizer stage, bounded by 80% of the receiving clock period, instead of a broad asynchronous clock-group false path. It expects the clocks to be created as `aclk` and `pclk`, and it stops with an error if a pin pattern matches nothing. It has not been run through Vivado in this repository.
- **Reset in one clock domain:** a reset on `aresetn` or on `presetn` resets both sides of both FIFOs. The combined reset `aresetn & presetn` asserts asynchronously, and each domain releases it through its own reset synchronizer. Before this, resetting only one domain left the pointers out of step, and words that were already read could come out again. A reset in either domain therefore clears both FIFOs, so any queued data is lost even if only one side was reset. That is intentional: the old behaviour could replay words that had already been read, or offer uninitialized words, which is worse than losing data that the reset side can no longer trust.
- **After a soft reset:** `CTRL[1]` reads back 0 as soon as the handshake finishes, but the `aclk` reset synchronizer releases the FIFO up to two `aclk` cycles later. Accesses in that gap are blocked and rejected with `SLVERR`, the same as accesses while the soft reset is busy. A `TX_DATA` write rejected because the FIFO is held in reset does not set `TX_OVERFLOW`, because the FIFO is not full. A full-word write into a full TX FIFO still sets `TX_OVERFLOW`.
- **`ENABLE` and `tx_valid`:** once a word is offered on `tx_valid`, it stays offered until `tx_ready` accepts it, even if `ENABLE` is cleared. `ENABLE` only stops the next word from being offered. A soft reset still clears a pending word.
- The handshake synchronizers are reset only by `aresetn` / `presetn`, not by the soft reset, so the request and acknowledge levels are not lost. A second `SOFT_RST` written while the handshake is busy is remembered and run after the first one finishes. The AXI4-Lite slave itself is not reset, so `BVALID`/`BRESP` still completes. While the handshake is busy, `aclk`-side FIFO writes and reads are blocked, and the `pclk` peripheral handshakes are blocked by a synchronized copy of the busy bit so one side cannot move data while the other side is still in reset.

---

## Verified Results

All results below are from actual tool runs via `./run.sh all`.

### Simulation & Assertions

| Testbench | Simulator | Checks Passed | Failed | Assertion Checks | Functional Coverage |
| --------- | --------- | ------------- | ------ | ---------------- | ------------------- |
| `tb_async_fifo` | Icarus Verilog 12.0 | 726 | 0 | 3,330 | — |
| `tb_async_fifo` | Verilator 5.032 | 726 | 0 | 3,327 | — |
| `tb_axi4lite_subsystem` | Icarus Verilog 12.0 | 943 | 0 | 6,628 | 24 / 24 bins (100%) |
| `tb_axi4lite_subsystem` | Verilator 5.032 | 943 | 0 | 6,627 | 24 / 24 bins (100%) |
| `tb_tx_partial_wstrb` | Icarus Verilog 12.0 | 51 | 0 | — | — |
| `tb_tx_partial_wstrb` | Verilator 5.032 | 51 | 0 | — | — |
| `tb_soft_reset_gap` | Icarus Verilog 12.0 | 21 | 0 | — | — |
| `tb_soft_reset_gap` | Verilator 5.032 | 21 | 0 | — | — |
| `tb_domain_reset` | Icarus Verilog 12.0 | 15 | 0 | — | — |
| `tb_domain_reset` | Verilator 5.032 | 15 | 0 | — | — |
| `tb_enable_tx_valid` | Icarus Verilog 12.0 | 65 | 0 | — | — |
| `tb_enable_tx_valid` | Verilator 5.032 | 63 | 0 | — | — |

`tb/tb_tx_partial_wstrb.sv` writes `TX_DATA` with `WSTRB` = `4'b0001`, `4'b0011`, `4'b1100`, `4'b1110` and `4'b0000`, first while the TX FIFO is empty and again while it is full with `TX_OVERFLOW` cleared. Every partial write must return `SLVERR`, leave `FIFO_LEVEL` unchanged, and leave `TX_OVERFLOW` unchanged. A full-word write must still return `OKAY` and push one word, and a full-word write into the full FIFO must still set `TX_OVERFLOW`.

Three directed tests were added for bugs found in review. Each one fails on the RTL from before its fix.

- `tb/tb_soft_reset_gap.sv` writes `TX_DATA` and reads `RX_DATA` in the cycles right after `soft_busy` drops, while the reset synchronizer still holds the `aclk` FIFO side in reset. An accepted access must really store or return the word, and a rejected one must return `SLVERR`.
- `tb/tb_domain_reset.sv` resets only `presetn`, or only `aresetn`, after words were written and drained. Both FIFO sides must be cleared, so no old or uninitialized word comes out. It also checks that a soft reset still works afterwards.
- `tb/tb_enable_tx_valid.sv` clears `ENABLE` while `tx_valid` is high and `tx_ready` is low. `tx_valid` and `tx_data` must stay stable until the word is accepted, and the next word must not be offered while disabled. A monitor checks the valid/ready rule on every `pclk` edge.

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
- **Yosys 0.70 (`synth -top axi4lite_async_fifo_top`), after the soft-reset handshake:**
  - Total cells: **2,881** (2,880 before the `TX_OVERFLOW` reset fix)
  - Total flip-flops: **1,244** (1,024 `$_DFFE_PP_` for the two 16x32 FIFO arrays + 220 control/pointer/sync/CSR FFs, including the new `tx_pending` flop)
  - Inferred latches (`$dlatch`): **0**
  - Full synthesis report saved in [`results/yosys_stat.txt`](results/yosys_stat.txt).
  - The same Yosys 0.70 build reported 2,830 cells and 1,233 flip-flops before this change. The earlier checked-in report was from Yosys 0.52 (2,920 cells, 1,233 flip-flops).

---


---

## SystemVerilog SVA and Constrained-Random Verification

The two existing testbenches are unchanged. A separate verification layer lives in `sv_verif/` and runs under **Verilator 5.055** with `--assert --timing`. The RTL stays Verilog-2001.

- **`sv_verif/axi4lite_sva_checker.sv`** — assertion checker instantiated by the new testbench. It checks:
  - `AWVALID`/`AWADDR`, `WVALID`/`WDATA`/`WSTRB`, `BVALID`/`BRESP`, `ARVALID`/`ARADDR`, and `RVALID`/`RDATA`/`RRESP` stay stable while `VALID` is high and `READY` is low
  - `BVALID` and `RVALID` are low while `aresetn` is low
  - `BRESP` and `RRESP` are only `OKAY` (`2'b00`) or `SLVERR` (`2'b10`)
  - no write into a full TX or RX FIFO, and no read from an empty TX or RX FIFO
  - AXI handshake outputs and `irq` are not X after reset
- **`sv_verif/tb_axi4lite_sv_random.sv`** — constrained-random testbench. An `axi_txn` class uses `rand` fields and constraints for read/write choice, address, data, `WSTRB`, AW/W order and skew, `BREADY`/`RREADY` delay, and idle gaps. A scoreboard checks write responses, read responses, `SCRATCH`, `VERSION`, `INT_EN`, `CTRL.ENABLE`, sticky `STATUS` error bits, and the order of words leaving the TX FIFO and read back from the RX FIFO.

### Measured results (`./run.sh sv`, seeds 1..10)

`./run.sh sv` builds the testbench once, then runs seeds 1 through 10 in parallel, together with the two negative checks. Each seed runs the directed tests, the corner cases, and 400 random transactions at each of the three clock ratios.

| Seed | Passed | Failed | Coverage | Assertion groups |
| ---- | ------ | ------ | -------- | ---------------- |
| 1 | 2189 | 0 | 39 / 39 | 13 / 13 |
| 2 | 2212 | 0 | 39 / 39 | 13 / 13 |
| 3 | 2233 | 0 | 39 / 39 | 13 / 13 |
| 4 | 2258 | 0 | 39 / 39 | 13 / 13 |
| 5 | 2254 | 0 | 39 / 39 | 13 / 13 |
| 6 | 2201 | 0 | 39 / 39 | 13 / 13 |
| 7 | 2229 | 0 | 39 / 39 | 13 / 13 |
| 8 | 2197 | 0 | 39 / 39 | 13 / 13 |
| 9 | 2229 | 0 | 39 / 39 | 13 / 13 |
| 10 | 2224 | 0 | 39 / 39 | 13 / 13 |
| **Total** | **22226** | **0** | **10 / 10 seeds** | **13 / 13** |

Assertion hit counts from seed 1 (cycles in which that check was exercised):

| Check group | Hits |
| ----------- | ---- |
| AW stall | 6 |
| W stall | 4 |
| B stall | 2227 |
| AR stall | 4 |
| R stall | 1419 |
| Reset entries | 1 |
| BRESP legal | 3189 |
| RRESP legal | 2014 |
| TX full | 630 |
| TX empty | 16690 |
| RX full | 148 |
| RX empty | 5811 |
| Known outputs | 15042 |

Directed corner cases, each with its own coverage bin:

- Soft reset with the TX and RX FIFOs full at 8:1 (`aclk` 100 MHz, `pclk` 12.5 MHz) and at 1:7 (`aclk` about 14.3 MHz, `pclk` 100 MHz). After the handshake, both domains show empty flags and zero pointers, and a fresh word is written and read back.
- Back-to-back soft resets, where the second write lands while the first handshake is still busy.
- Soft reset while `RVALID` is stalled because `RREADY` is low.
- TX fill `DEPTH-1 -> DEPTH -> DEPTH-1 -> DEPTH`.
- Simultaneous TX write and peripheral pop at full, and a write into an empty TX FIFO with the peripheral already ready to pop.
- Pointer wraparound across `2*DEPTH` and `4*DEPTH` transfers.
- Partial `WSTRB` writes to `TX_DATA`, both while the TX FIFO is full and during random traffic. They must return `SLVERR`, must not push, and must not set `TX_OVERFLOW`. This has its own coverage bin, `tx_partial_wr`.

The scoreboard and the expected `BRESP` now treat a `TX_DATA` write with `WSTRB != 4'b1111` as rejected: `SLVERR`, no push into the TX model, and no overflow. Before this update the scoreboard still expected `OKAY` and a push, so `./run.sh sv` failed on every seed.

Negative runs confirm the checker is live:

- `+fault_aw_addr` changes `AWADDR` while `AWVALID` waits for `AWREADY`. The run stops on `a_awaddr_stable`.
- `+fault_w_drop` drops `WVALID` while `WVALID` waits for `WREADY`. The run stops on `a_wvalid_stable`.

Functional coverage is now **39 / 39** bins: the previous 28 bins, plus soft reset at 8:1, soft reset at 1:7, soft reset with the FIFOs full, back-to-back soft reset, soft reset during a stalled read, `DEPTH-1`/`DEPTH` oscillation, simultaneous access at full, simultaneous access at empty, wrap across `2*DEPTH`, wrap across `4*DEPTH`, and partial `WSTRB` rejection on `TX_DATA`.

Lint:

- RTL `verilator --lint-only -Wall` with Verilator 5.032: **0 warnings**.
- RTL + `sv_verif/` with Verilator 5.055 `-Wall -Wno-SYNCASYNCNET`: **0 warnings**. The two `SYNCASYNCNET` messages come from the existing reset synchronizer in `rtl/cdc_sync.v`. Verilator 5.055 also reports them on the RTL alone. Verilator 5.032 does not.

### How to run the SystemVerilog suite

```bash
./run.sh sv    # Verilator 5.055: seeds 1..10 of the SVA + constrained-random testbench, plus two negative checks
```

Terminal output of `./run.sh sv`: 10/10 seeds passed, 22226 checks passed and 0 failed, 13/13 assertion groups exercised, 39/39 coverage bins including the reset and FIFO boundary cases, and both injected protocol violations caught.

![Terminal output of ./run.sh sv](docs/images/sv_random_terminal.png)

GTKWave capture of `results/axi4lite_sv_random.vcd` during randomized traffic. `AWVALID` and `WVALID` arrive with different skew, and `BREADY`/`RREADY` stay low while the corresponding response is valid.

![GTKWave: randomized AXI4-Lite AW/W skew and BREADY/RREADY backpressure](docs/images/sv_random_waveform.png)

## Used by the NOVA-8 mini-SoC

This peripheral is also connected to my NOVA-8 CPU in the
[NOVA-8-CPU](https://github.com/Srishanth6/NOVA-8-CPU) repo, under [`soc/`](https://github.com/Srishanth6/NOVA-8-CPU/tree/main/soc).
NOVA-8 reaches the CSRs and the TX/RX FIFOs through an 8-bit MMIO to AXI4-Lite master bridge,
and the copy of the RTL there matches commit `f19e25f`, including the full-word `WSTRB` rule for `TX_DATA`.

## How to Run

### Linux / WSL (Icarus Verilog + Verilator + Yosys)
```bash
./run.sh all     # Run Verilator lint, Icarus & Verilator tests, and Yosys synthesis
./run.sh lint    # Verilator --lint-only -Wall
./run.sh test    # tb_async_fifo, tb_axi4lite_subsystem, tb_tx_partial_wstrb, tb_soft_reset_gap, tb_domain_reset and tb_enable_tx_valid (generates results/axi4lite_cdc.vcd)
./run.sh sv      # SystemVerilog SVA checker, constrained-random multi-seed regression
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
